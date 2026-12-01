"""Build high-detail display meshes from robot source folders or ZIP archives.

Requires numpy and fast-simplification (offline build only).
Usage: python import_robot_models.py --q1 /path/qyro-q1-urdf-main \
    --t1 /path/qyro-t1-urdf-main
URDF origins, axes, materials and scales are copied without changes.
"""
import argparse
import hashlib
import json
import struct
import zipfile
from pathlib import Path
import xml.etree.ElementTree as ET

import numpy as np
import fast_simplification
from scipy.spatial import ConvexHull, QhullError


QUALITY_TARGETS = {
    'mobile': (650, 1000),
    'high': (8000, 24000),
    'original': (None, None),
}
DETAILED_MESHES = {'torso_link.stl', 'head_link.stl', 'baselink.stl', 'pelvis.stl'}


def corner_normals(binary, crease_degrees=45):
    """Angle-weighted smooth shading, keeping mechanical creases sharp."""
    packed = np.frombuffer(binary, dtype='<f4').reshape(-1, 12)
    faces = packed[:, :9].reshape(-1, 3, 3).astype(np.float64)
    normals = packed[:, 9:].astype(np.float64)
    _, inverse = np.unique(faces.reshape(-1, 3), axis=0, return_inverse=True)
    adjacent = [[] for _ in range(int(inverse.max()) + 1)]
    angles = np.empty((len(faces), 3))
    for k in range(3):
        a = faces[:, (k + 1) % 3] - faces[:, k]
        b = faces[:, (k + 2) % 3] - faces[:, k]
        angles[:, k] = np.arctan2(np.linalg.norm(np.cross(a, b), axis=1),
                                 np.einsum('ij,ij->i', a, b))
    for corner, vertex in enumerate(inverse):
        adjacent[vertex].append(corner)
    result = np.empty((len(faces) * 3, 3))
    threshold = np.cos(np.deg2rad(crease_degrees))
    for corners in adjacent:
        corners = np.asarray(corners)
        ns = normals[corners // 3]
        weights = angles.reshape(-1)[corners]
        for corner, n in zip(corners, ns):
            keep = ns @ n >= threshold
            smooth = (ns[keep] * weights[keep, None]).sum(axis=0)
            length = np.linalg.norm(smooth)
            result[corner] = smooth / length if length > 1e-12 else n
    return result.astype('<f4').tobytes()


def simplify(raw, target=None):
    if len(raw) < 84:
        raise ValueError('Expected binary STL')
    count = struct.unpack_from('<I', raw, 80)[0]
    if len(raw) != 84 + count * 50:
        raise ValueError('Expected binary STL')
    dtype = np.dtype([
        ('normal', '<f4', (3,)), ('vertices', '<f4', (3, 3)), ('attr', '<u2'),
    ])
    faces = np.frombuffer(raw, dtype=dtype, offset=84)['vertices'].astype(np.float64)
    if target is not None and count > target:
        points, inverse = np.unique(faces.reshape(-1, 3), axis=0, return_inverse=True)
        indices = inverse.reshape(-1, 3).astype(np.int32)
        points, indices = fast_simplification.simplify(
            points, indices, target_count=target, agg=3, preserve_border=True,
        )
        faces = points[indices]
    normals = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])
    lengths = np.linalg.norm(normals, axis=1)
    keep = lengths > 1e-12
    faces, normals, lengths = faces[keep], normals[keep], lengths[keep]
    normals /= lengths[:, None]
    packed = np.concatenate([faces.reshape(-1, 9), normals], axis=1).astype('<f4')
    return packed.tobytes(), count, len(packed)


def source_files(path, urdf_name):
    if path.is_dir():
        urdfs = list(path.rglob(urdf_name))
        meshes = {p.name.lower(): (p.name, p.read_bytes())
                  for p in sorted(path.rglob('*')) if p.suffix.lower() == '.stl'}
        if len(urdfs) != 1:
            raise ValueError(f'Expected one {urdf_name} in {path}')
        return urdfs[0].read_bytes(), meshes
    with zipfile.ZipFile(path) as archive:
        urdfs = [p for p in archive.namelist() if Path(p).name == urdf_name]
        if len(urdfs) != 1:
            raise ValueError(f'Expected one {urdf_name} in {path}')
        meshes = {Path(p).name.lower(): (Path(p).name, archive.read(p))
                  for p in sorted(archive.namelist()) if p.lower().endswith('.stl')}
        return archive.read(urdfs[0]), meshes


def import_model(path, kind, urdf_name, output, quality='high'):
    urdf, meshes = source_files(path, urdf_name)
    # Only visual meshes are shipped; collision geometry remains in the URDF.
    required = {Path(v.attrib['filename']).name.lower()
                for v in ET.fromstring(urdf).findall('./link/visual/geometry/mesh')}
    missing = required - meshes.keys()
    if missing:
        raise ValueError(f'Missing visual meshes: {sorted(missing)}')
    directory = output / kind
    mesh_dir = directory / 'meshes'
    mesh_dir.mkdir(parents=True, exist_ok=True)
    manifest, details, support = {}, {}, {}
    ordinary_target, detailed_target = QUALITY_TARGETS[quality]
    for key in sorted(required):
        name, raw = meshes[key]
        target = detailed_target if key in DETAILED_MESHES else ordinary_target
        binary, original, rendered = simplify(raw, target)
        output_name = name + '.bin'
        (mesh_dir / output_name).write_bytes(binary)
        (mesh_dir / (output_name + '.normals')).write_bytes(corner_normals(binary))
        vertices = np.unique(
            np.frombuffer(binary, dtype='<f4').reshape(-1, 12)[:, :9].reshape(-1, 3),
            axis=0,
        )
        try:
            vertices = vertices[ConvexHull(vertices).vertices]
        except QhullError:
            pass  # Planar/linear meshes can keep their unique vertices.
        support[key] = vertices.reshape(-1).tolist()
        manifest[key] = output_name
        details[key] = {
            'source_sha256': hashlib.sha256(raw).hexdigest(),
            'original_triangles': original, 'rendered_triangles': rendered,
        }
        print(kind, name, original, '->', rendered)
    (directory / 'robot.urdf').write_bytes(urdf)
    (directory / 'meshes.json').write_text(json.dumps(manifest, indent=2) + '\n')
    (directory / 'contact_points.json').write_text(json.dumps(support, separators=(',', ':')) + '\n')
    (directory / 'model_source.json').write_text(json.dumps({
        'source': path.name, 'urdf': urdf_name, 'quality': quality,
        'normal_crease_degrees': 45,
        'urdf_sha256': hashlib.sha256(urdf).hexdigest(),
        'meshes': details,
    }, indent=2) + '\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--q1', type=Path, required=True)
    parser.add_argument('--t1', type=Path, required=True)
    parser.add_argument('--output', type=Path, default=Path('assets/robots'))
    parser.add_argument('--quality', choices=QUALITY_TARGETS, default='high')
    args = parser.parse_args()
    import_model(args.q1, 'q1', 'q1_v3.urdf', args.output, args.quality)
    import_model(args.t1, 't1', 'T1-V2.urdf', args.output, args.quality)
