# Smart Assistant — Phase 1 (development preview)

Native ARMv7/iOS 9 smart display for a rootful jailbroken iPad 2. Source-links Legacy iOS Kit from a checked-in, pinned upstream source snapshot. No Apple developer membership, no external AI API or cloud fallback.

## Phase 1.1 — Offline fallback
See [offline/README.md](offline/README.md) for automatic/standalone/server modes, on-device typed commands, optional PocketSphinx speech and an experimental int8 language runtime. Since 0.2, the core bundles a real ~357k-parameter int8 Transformer trained on a small local household Q&A corpus; no server is required for that model. It is not a broad general-purpose LLM. The optional speech engine remains independently installable.

## What works in this source
- Native UIKit clock, settings, typed chat, push-to-talk and Home Assistant dashboard.
- On-iPad AVSpeechSynthesizer (installed English voice required) and local clock response; optional higher-quality Piper speech on Cerberus.
- On Cerberus: faster-whisper CPU int8 with local model files, local Ollama, configured Home Assistant state read and explicit light/switch on/off. The LLM cannot invoke device services.
- Gateway job polling accommodates slow local inference. No recorded audio or chat history intentionally persisted; in-memory completed jobs may remain until the next request evicts them or the process exits.
- Internet-independent after model/tool installation. Full-quality AI requires the gateway; offline fallback is described above. No wake word or background recording yet.

## Cerberus setup
Use Python 3.10+ and a dedicated unprivileged account. From the repository:
```sh
python3 -m venv .venv
. .venv/bin/activate
pip install -r gateway/requirements.txt
cp gateway/config.example.json config.json
# Example local model download during initial setup (internet required):
python -c "from huggingface_hub import snapshot_download; snapshot_download('Systran/faster-whisper-base.en', local_dir='models/whisper-base.en')"
ollama pull qwen2.5:3b
```
Edit config.json: absolute whisper_model path (e.g. the models directory above), local Ollama and HA origins (private numeric addresses or localhost), desired installed model, and a friendly-name-to-entity mapping. Use simple unique English names. Never include credentials in configuration or Git. In HA create a dedicated non-admin user and long-lived token; limit its permissions where available. Gateway config only allows named lights/switches to be changed, sensors read-only; don't expose security-sensitive devices or critical loads. Configure HA integration and devices to work locally as well.

```sh
export SMART_TOKEN="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
# Save this token securely before closing your shell; enter it on the iPad.
read -rs HA_TOKEN; export HA_TOKEN
SMART_CONFIG=config.json python -m gateway.server
```
Default bind is localhost:8765. Recommended: put behind a trusted LAN-only HTTPS reverse proxy with TLS compatible with iOS 9 and a certificate the iPad trusts. Never publish the service or Ollama port to the internet. For isolated trusted LAN testing only, change bind to the private LAN IP, restrict the port with a firewall and use the explicit HTTP opt-in in the iPad settings. HTTP exposes tokens, transcripts and recordings to the network. Disable access from guest/untrusted devices. Configure a persistent service with a protected environment file if desired; do not put secrets into shell history or Git. The app never disables TLS certificate validation.

For optional Piper speech, install piper-tts in the same venv and download a supported voice .onnx + .onnx.json during setup; configure piper_model and piper_executable. If unavailable or output exceeds the response limit, iPad speech is used instead. No cloud fallback. Keep models outside the build workspace.

## Voice and text
Tap to speak and tap again to stop (maximum 20 seconds); or type:
- "Turn on the living room lights" / "Turn off the living room lights"
- "Status room temperature"
- "What time is it?"
- Ask a general question (Ollama).
Only exact supported commands can change allowlisted devices. Natural-language multi-step control, wake word, conversational memory and richer controls are future phases. Dashboard refresh is manual. The UI uses large controls with both orientations supported; device testing remains required.

## Package and CI
```sh
# LIK_JOB_DIR must be an existing isolated temporary directory.
python3 scripts/resources.py
bash offline/prepare_model.sh
make package FINALPACKAGE=1 THEOS_PACKAGE_FORMAT=deb THEOS_PACKAGE_COMPRESSION=gzip
python3 vendor/Legacy-iOS-Kit/scripts/verify_package.py packages/*.deb --package uk.co.ryvor.smartassistant --app SmartAssistant
```
The kit is vendored from the private upstream repository at the exact commit in `vendor/Legacy-iOS-Kit/UPSTREAM_COMMIT`, so CI needs no cross-repository secret. Update the snapshot only through a reviewed PR: replace the selected include/src/scripts files, kit.mk, VERSION and native smoke test from a new upstream commit, update UPSTREAM_COMMIT, and re-run both runners. Do not modify kit code in this app; upstream fixes belong in Legacy-iOS-Kit. Mac runs host tests and the kit native smoke test; Linux/Cerberus builds and verifies the actual iOS package using the kit toolchain. Isolated build temp, cancellation of superseded runs and 7-day artifact retention keep the runner tidy. Tests use fakes and do not contact live HA, load LLMs or download voice models. Build artifact is for device trials only; not automatically published to Zebra.

## Acceptance before release
1. Both self-hosted runner jobs pass.
2. Install .deb via Zebra/local package install, confirm ARMv7 launch and Keychain pairing.
3. With WAN disconnected but LAN up, record a question, hear a response, refresh states and operate a test light.
4. Disconnect Wi-Fi: local clock/typed time and installed voice still work; gateway requests show a useful failure.
5. Verify memory, audio routing, TLS, responsiveness and model performance on the actual iPad and Cerberus. Do not enable unattended operation until checked.
