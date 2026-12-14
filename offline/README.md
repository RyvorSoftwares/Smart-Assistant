# Phase 1.1 — Standalone processing

The core app is independent of all optional model packages. Since 0.2 it includes a small trained neural Transformer and its tokenizer. The model is trained from scratch at build time on the checked-in assistant_examples.json corpus, exported as int8, and tested using native C inference. Its approximately 357k parameters and 128-token context are intended for limited short household Q&A and experimentation, not general knowledge or reliable advice. It uses the pinned llama2.c inference code in-process on a serial background queue, releases weights and caches after each answer, and checks for cancellation at each generated token. No jailbreak-specific child process is required for this bundled model. The larger external runtime remains optional. The core release is blocked if the bundled model, tokenizer, native inference smoke test or app icons are missing. Automatic mode (default) handles supported typed commands locally first, then tries the server; if it cannot submit a request, it falls back to the iPad. Standalone never sends requests to the gateway. Server-only requires a configured gateway. An accepted server job is never retried automatically; its outcome may be unknown. Home Assistant is not independently connected in this version, so offline mode cannot send device actions.

## Core commands (no models needed)
Examples: "what time is it", "what is the date", "set a timer for five minutes", "cancel timer", "timer status", "what is seven times six", "remember buy milk", "show notes", "clear notes". One persistent timer, up to 24 hours; local notifications depend on permission and iOS. Notes are not timed reminders. All supported commands can use installed iOS speech synthesis. Automatic mode works without even configuring a server.

## Offline speech pack
Optional signed ARMv7 worker using PocketSphinx 5.0.0, English acoustic model, restricted grammar. Record, decode, then explicitly review the transcript and press Send. Restricted vocabulary (see commands.jsgf), not full dictation; US acoustic model may struggle with UK accents. No always-listening. Each worker exits before text processing begins.

## Experimental language runtime
The optional runtime is pinned llama2.c runq.c (int8 Llama 2 version-2 checkpoints), **not** SmolLM2 or GGUF. No larger external instruction-trained weights are included in this optional runtime; the core already contains a tiny separately trained model. Use a trusted compatible assistant-trained checkpoint and matching llama2.c tokenizer, placed as root-owned read-only files at /usr/libexec/smartassistant/assistant.bin and tokenizer.bin. The worker rejects oversized/unsupported headers, enforces a 48 MiB checkpoint limit and limits generation to 48 new tokens with 128 or 256 context tokens. This is intended for an approximately 15–42M custom model, not a 135M model. TinyStories weights are only appropriate for runtime smoke tests, not household answers. Do not install untrusted model files. The runtime is experimental and opt-in, never connected to home-control tools.

## Build
On Cerberus, after legacy toolchain setup, run:
```sh
bash offline/build-packs.sh "$LIK_JOB_DIR/offline-packages"
```
Requires cmake, git, dpkg-deb, clang/ldid and the pinned source downloads during build. No download at runtime. Install the core .deb first, then the speech pack and optionally the experimental runtime. The packages are intended for testing before Zebra publication. Do not redistribute third-party models without checking their licences. The script includes upstream engine licence files.

The worker supervisor uses posix_spawn, fixed rootful paths, a private temporary request directory, minimal environment, one serial queue, result/recording size limits, a timeout (45s STT, 90s LLM), and cancellation on background/memory warning. Child processes exit before the next engine starts, which reclaims their allocations. Real jailbreak process-launch policy, iOS jetsam limits, audio recognition, peak memory and speed remain to be validated. If launch is prohibited, core typed commands still work. Do not disable iOS memory protection to accommodate a model.
