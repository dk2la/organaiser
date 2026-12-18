# Capture pipeline: cloud streaming STT, one LLM call over the command layer

A Capture is transcribed by a cloud streaming speech-to-text service (ElevenLabs Scribe realtime by default, behind an adapter) and the transcript is sent to one LLM via OpenRouter (default Claude Haiku, user-selectable model) with the command layer's create commands as tools; the returned tool calls become Proposals the user confirms one by one. On-device Apple Speech and Whisper were rejected because their Russian (and English) recognition quality was not good enough for the user. Without a network, audio is queued on the device and deleted right after transcription.

## Considered Options

- **Two-stage parsing with Jev (TypeSafe AI) as a splitter.** Jev would split the transcript into typed actions (JSON) and an LLM would then fill in each action. Deferred, not rejected: Jev is in early access, its Russian support is unknown and it cannot generate text such as titles. It can be added later as a stage in front of the LLM without changing the Proposal flow.
- **Free OpenRouter models as default.** Rejected as a default because providers may log or train on prompts that contain personal data; still selectable manually.

## Consequences

- API keys (OpenRouter, STT) live in the Keychain, synced via iCloud Keychain; there is still no own backend (see ADR 0001).
- In the MVP, voice only creates things (Events, Tasks, Notes, explicitly requested Projects, Deadlines, Planned dates); editing existing items by voice comes later.
