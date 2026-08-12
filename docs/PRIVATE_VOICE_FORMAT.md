# Private voice GGUF format

## Purpose

The runtime can reuse zero-shot conditioning without decoding and extracting
the same reference WAV for every sentence. A voice GGUF contains the derived
CosyVoice3 prompt state and can be loaded once into the process.

Each voice entry contains:

| Key | Type | Meaning |
| --- | --- | --- |
| `voice.<name>.prompt_speech_tokens` | `int32[T]` | speech-tokenizer-v3 output |
| `voice.<name>.prompt_text` | UTF-8 string | complete CosyVoice3 conditioning prompt |
| `voice.<name>.spk_emb` | `float32[192]` | CAMPPlus speaker embedding |
| `voice.<name>.ref_mel` | `float32[T_mel,80]` | 24 kHz matcha-style reference mel |
| `voice.names` | string array | voice names included in the bundle |

The prompt text must have exactly one boundary and a non-empty transcript:

```text
You are a helpful assistant.<|endofprompt|><exact reference transcript>
```

A bare transcript is not equivalent. Incorrect framing can cause the reference
content to be interpreted as synthesis input.

## What the public repository does not provide

This patch repository does not duplicate the converter. The locked CrispASR
source already contains `models/convert-cosyvoice3-voices-to-gguf.py`, which
accepts a JSON manifest containing a voice name, reference WAV, and complete
prompt text. Use that upstream tool in its own Python environment after checking
its current dependency and model licenses. A minimal manifest has this shape:

```json
[
  {
    "name": "my-authorized-voice",
    "wav": "C:/path/to/reference.wav",
    "prompt_text": "You are a helpful assistant.<|endofprompt|><exact transcript>"
  }
]
```

The reload patch documents the runtime boundary for the resulting GGUF bundle.
The manifest, reference WAV, generated voice GGUF, and ONNX cache are ignored by
this repository and must not be committed.

## Security and consent

A voice bundle is derived from a person's recording and is reusable. Treat it
as sensitive data even though it is not the original waveform:

- obtain the speaker's informed authorization;
- never use a client-supplied filesystem path directly;
- keep plaintext staging short-lived and access-controlled;
- authenticate the mapping from account/voice ID to opaque reload handle;
- bind encrypted storage to the intended model/prompt format version;
- delete staging files after the runtime has consumed them;
- clear runtime state when the account or authorization context changes.

The patch validates a narrow reload directory and opaque handle shape, and it
preserves the previous voice table on parse failure. It does not implement user
accounts, encryption key management, quotas, or remote authorization.
