import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:ros_flutter_gui_app/l10n/app_localizations.dart';
import 'package:ros_flutter_gui_app/service/ssh_config.dart';
import 'package:ros_flutter_gui_app/service/ssh_private_key.dart';

class SshSettingsResult {
  const SshSettingsResult(this.config, this.install);
  final RobotSshConfig config;
  final bool install;
}

Future<SshSettingsResult?> showSshSettingsDialog({
  required BuildContext context,
  required RobotSshConfigStore store,
  RobotSshConfig? existing,
  String? host,
  bool allowInstall = false,
  Future<SshPrivateKeyFile?> Function()? privateKeyPicker,
}) async {
  final username = TextEditingController(text: existing?.username ?? '');
  final password = TextEditingController(text: existing?.password ?? '');
  final passphrase = TextEditingController(
    text: existing?.privateKeyPassphrase ?? '',
  );
  final sudoPassword = TextEditingController(
    text: existing?.sudoPassword ?? '',
  );
  var authMethod = existing?.authMethod ?? SshAuthMethod.password;
  var privateKey = existing?.privateKey ?? '';
  var privateKeyName = existing?.privateKeyName ?? '';
  bool pickingKey = false;
  final port = TextEditingController(text: '${existing?.port ?? 22}');
  final distro = TextEditingController(text: existing?.rosDistro ?? '');
  final setup = TextEditingController(
    text: existing?.workspaceSetup ?? RobotSshConfig.defaultWorkspaceSetup,
  );
  final domain = TextEditingController(text: '${existing?.domainId ?? 0}');
  final form = GlobalKey<FormState>();
  final strings = AppLocalizations.of(context)!;
  bool saving = false;
  bool install = false;
  String? saveError;
  final result = await showDialog<SshSettingsResult>(
    context: context,
    barrierDismissible: false,
    builder:
        (dialogContext) => StatefulBuilder(
          builder:
              (context, setDialogState) => PopScope(
                canPop: !saving && !pickingKey,
                child: AlertDialog(
                  title: Text(
                    allowInstall
                        ? strings.bridge_install_title
                        : strings.ssh_settings,
                  ),
                  content: SizedBox(
                    width: 380,
                    child: SingleChildScrollView(
                      child: Form(
                        key: form,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              allowInstall
                                  ? strings.connection_install_hint
                                  : strings.ssh_global_hint,
                            ),
                            const SizedBox(height: 8),
                            if (allowInstall && host != null)
                              Text(
                                host,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: username,
                              enabled: !saving,
                              autocorrect: false,
                              decoration: InputDecoration(
                                labelText: strings.ssh_username,
                              ),
                              validator:
                                  (value) =>
                                      value == null || value.trim().isEmpty
                                          ? strings.required_field
                                          : null,
                            ),
                            const SizedBox(height: 12),
                            SegmentedButton<SshAuthMethod>(
                              segments: [
                                ButtonSegment(
                                  value: SshAuthMethod.password,
                                  label: Text(strings.ssh_auth_password),
                                  icon: const Icon(Icons.password),
                                ),
                                ButtonSegment(
                                  value: SshAuthMethod.privateKey,
                                  label: Text(strings.ssh_auth_private_key),
                                  icon: const Icon(Icons.key),
                                ),
                              ],
                              selected: {authMethod},
                              onSelectionChanged:
                                  saving || pickingKey
                                      ? null
                                      : (values) => setDialogState(() {
                                        authMethod = values.single;
                                        saveError = null;
                                      }),
                            ),
                            const SizedBox(height: 12),
                            if (authMethod == SshAuthMethod.password)
                              TextFormField(
                                key: const ValueKey('ssh-password'),
                                controller: password,
                                enabled: !saving,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: InputDecoration(
                                  labelText: strings.ssh_password,
                                ),
                                validator:
                                    (value) =>
                                        value == null ||
                                                value.isEmpty ||
                                                value.contains(
                                                  RegExp(r'[\r\n]'),
                                                )
                                            ? strings.required_field
                                            : null,
                              )
                            else ...[
                              FormField<String>(
                                validator:
                                    (_) =>
                                        privateKey.isEmpty
                                            ? strings.ssh_private_key_required
                                            : null,
                                builder:
                                    (field) => Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        OutlinedButton.icon(
                                          key: const ValueKey(
                                            'choose-ssh-private-key',
                                          ),
                                          icon: const Icon(Icons.folder_open),
                                          label: Text(
                                            privateKeyName.isEmpty
                                                ? strings.ssh_choose_private_key
                                                : privateKeyName,
                                          ),
                                          onPressed:
                                              saving || pickingKey
                                                  ? null
                                                  : () async {
                                                    setDialogState(() {
                                                      pickingKey = true;
                                                      saveError = null;
                                                    });
                                                    try {
                                                      final selected =
                                                          await (privateKeyPicker ??
                                                              selectSshPrivateKey)();
                                                      if (!dialogContext
                                                              .mounted ||
                                                          selected == null) {
                                                        return;
                                                      }
                                                      setDialogState(() {
                                                        privateKey =
                                                            selected.content;
                                                        privateKeyName =
                                                            selected.name;
                                                        passphrase.clear();
                                                        field.didChange(
                                                          privateKey,
                                                        );
                                                      });
                                                    } catch (_) {
                                                      if (dialogContext
                                                          .mounted) {
                                                        setDialogState(
                                                          () =>
                                                              saveError =
                                                                  strings
                                                                      .ssh_private_key_error,
                                                        );
                                                      }
                                                    } finally {
                                                      if (dialogContext
                                                          .mounted) {
                                                        setDialogState(
                                                          () =>
                                                              pickingKey =
                                                                  false,
                                                        );
                                                      }
                                                    }
                                                  },
                                        ),
                                        Text(
                                          strings.ssh_private_key_hint,
                                          style:
                                              Theme.of(
                                                context,
                                              ).textTheme.bodySmall,
                                        ),
                                        if (field.hasError)
                                          Text(
                                            field.errorText!,
                                            style: TextStyle(
                                              color:
                                                  Theme.of(
                                                    context,
                                                  ).colorScheme.error,
                                            ),
                                          ),
                                      ],
                                    ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const ValueKey('ssh-key-passphrase'),
                                controller: passphrase,
                                enabled: !saving,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: InputDecoration(
                                  labelText: strings.ssh_private_key_passphrase,
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const ValueKey('ssh-sudo-password'),
                                controller: sudoPassword,
                                enabled: !saving,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: InputDecoration(
                                  labelText: strings.ssh_sudo_password,
                                  helperText: strings.ssh_sudo_hint,
                                ),
                                validator:
                                    (value) =>
                                        (value ?? '').contains(
                                              RegExp(r'[\r\n]'),
                                            )
                                            ? strings.required_field
                                            : null,
                              ),
                            ],
                            const SizedBox(height: 12),
                            ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              childrenPadding: const EdgeInsets.only(
                                bottom: 12,
                              ),
                              title: Text(strings.advanced_settings),
                              children: [
                                TextFormField(
                                  controller: port,
                                  enabled: !saving,
                                  keyboardType: TextInputType.number,
                                  validator: (value) {
                                    final number = int.tryParse(value ?? '');
                                    return number != null &&
                                            number > 0 &&
                                            number <= 65535
                                        ? null
                                        : strings.invalid_port;
                                  },
                                  decoration: InputDecoration(
                                    labelText: strings.ssh_port,
                                  ),
                                ),
                                TextFormField(
                                  controller: distro,
                                  enabled: !saving,
                                  decoration: InputDecoration(
                                    labelText: strings.ros_distro,
                                    hintText: 'humble / jazzy / kilted',
                                  ),
                                  validator:
                                      (value) =>
                                          value!.trim().isEmpty ||
                                                  RegExp(
                                                    r'^[a-z][a-z0-9_]*$',
                                                  ).hasMatch(value.trim())
                                              ? null
                                              : strings.invalid_distro,
                                ),
                                TextFormField(
                                  controller: setup,
                                  enabled: !saving,
                                  decoration: InputDecoration(
                                    labelText: strings.workspace_setup,
                                    hintText:
                                        RobotSshConfig.defaultWorkspaceSetup,
                                  ),
                                  validator:
                                      (value) =>
                                          value!.trim().isEmpty ||
                                                  (value.trim().startsWith(
                                                        '/',
                                                      ) &&
                                                      !value.contains('\n'))
                                              ? null
                                              : strings.invalid_setup,
                                ),
                                TextFormField(
                                  controller: domain,
                                  enabled: !saving,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'ROS_DOMAIN_ID (0–232)',
                                  ),
                                  validator: (value) {
                                    final id = int.tryParse(value ?? '');
                                    return id != null && id >= 0 && id <= 232
                                        ? null
                                        : strings.invalid_domain;
                                  },
                                ),
                              ],
                            ),
                            if (allowInstall)
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                value: install,
                                onChanged:
                                    saving
                                        ? null
                                        : (value) => setDialogState(
                                          () => install = value ?? false,
                                        ),
                                title: Text(strings.auto_install_bridge),
                                subtitle:
                                    install
                                        ? Text(strings.auto_install_description)
                                        : null,
                              ),
                            if (saveError != null)
                              Text(
                                saveError!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed:
                          saving || pickingKey
                              ? null
                              : () => Navigator.pop(dialogContext),
                      child: Text(strings.ssh_cancel),
                    ),
                    FilledButton(
                      onPressed:
                          saving || pickingKey
                              ? null
                              : () async {
                                if (!form.currentState!.validate()) return;
                                final config = RobotSshConfig(
                                  username: username.text.trim(),
                                  authMethod: authMethod,
                                  password:
                                      authMethod == SshAuthMethod.password
                                          ? password.text
                                          : '',
                                  privateKey:
                                      authMethod == SshAuthMethod.privateKey
                                          ? privateKey
                                          : '',
                                  privateKeyName:
                                      authMethod == SshAuthMethod.privateKey
                                          ? privateKeyName
                                          : '',
                                  privateKeyPassphrase:
                                      authMethod == SshAuthMethod.privateKey
                                          ? passphrase.text
                                          : '',
                                  sudoPassword:
                                      authMethod == SshAuthMethod.privateKey
                                          ? sudoPassword.text
                                          : '',
                                  port: int.parse(port.text),
                                  rosDistro: distro.text.trim(),
                                  workspaceSetup: setup.text.trim(),
                                  domainId: int.parse(domain.text),
                                );
                                if (!config.isValid) {
                                  setDialogState(
                                    () =>
                                        saveError =
                                            strings.ssh_credentials_hint,
                                  );
                                  return;
                                }
                                setDialogState(() {
                                  saving = true;
                                  saveError = null;
                                });
                                try {
                                  if (authMethod == SshAuthMethod.privateKey) {
                                    try {
                                      await compute(validateSshPrivateKey, (
                                        content: config.privateKey,
                                        passphrase: config.privateKeyPassphrase,
                                      ));
                                    } catch (_) {
                                      if (dialogContext.mounted) {
                                        setDialogState(() {
                                          saving = false;
                                          saveError =
                                              strings.ssh_private_key_invalid;
                                        });
                                      }
                                      return;
                                    }
                                  }
                                  await store.save(config);
                                  if (dialogContext.mounted) {
                                    Navigator.pop(
                                      dialogContext,
                                      SshSettingsResult(config, install),
                                    );
                                  }
                                } catch (error) {
                                  if (dialogContext.mounted) {
                                    setDialogState(() {
                                      saving = false;
                                      saveError = strings.ssh_config_error;
                                    });
                                  }
                                }
                              },
                      child: Text(
                        install ? strings.save_and_install : strings.ssh_save,
                      ),
                    ),
                  ],
                ),
              ),
        ),
  );
  await Future<void>.delayed(const Duration(milliseconds: 300));
  for (final controller in [
    username,
    password,
    passphrase,
    sudoPassword,
    port,
    distro,
    setup,
    domain,
  ]) {
    controller.dispose();
  }
  return result;
}
