import unittest
import numpy as np
from import_robot_models import corner_normals


class CornerNormalsTest(unittest.TestCase):
    def test_curved_surface_smooths_but_right_angle_stays_sharp(self):
        for angle in (30, 90):
            radians = np.deg2rad(angle)
            faces = np.array([[[0, 0, 0], [1, 0, 0], [0, 1, 0]],
                              [[1, 0, 0], [0, 0, 0], [0, -np.cos(radians), np.sin(radians)]]])
            ns = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])
            ns /= np.linalg.norm(ns, axis=1)[:, None]
            binary = np.concatenate([faces.reshape(-1, 9), ns], axis=1).astype('<f4').tobytes()
            actual = np.frombuffer(corner_normals(binary), dtype='<f4').reshape(2, 3, 3)
            np.testing.assert_allclose(np.linalg.norm(actual, axis=2), 1, atol=1e-6)
            if angle == 30:
                np.testing.assert_allclose(actual[0, 0], actual[1, 1], atol=1e-6)
                self.assertGreater(actual[0, 0, 1], 0.1)
            else:
                np.testing.assert_allclose(actual[0], np.tile(ns[0], (3, 1)), atol=1e-6)
                np.testing.assert_allclose(actual[1], np.tile(ns[1], (3, 1)), atol=1e-6)


if __name__ == '__main__':
    unittest.main()
