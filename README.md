# CosyVoice3 GGUF Streaming

Model-level PCM streaming and bounded Flow K/V reuse for CosyVoice3 on the
CrispASR C++/GGUF runtime. The implementation targets Windows CUDA, keeps the
original model weights unchanged, and is distributed as a replayable patch set.

## What this project changes

- converts a reusable CosyVoice3 prompt state into a load-once GGUF voice pack;
- fixes Unicode sentence boundaries so Chinese tails are submitted correctly;
- emits new 24 kHz PCM while the autoregressive model is still producing the
  remainder of the same sentence;
- caches stable Flow DiT attention blocks instead of recomputing the full
  prefix for every callback;
- keeps reusable K/V blocks on the GPU up to a configurable budget and falls
  back to host F16 storage when that budget is exhausted.

This is sentence-internal TTS streaming, not a duplex conversational system and
not post-hoc chunking of a completed WAV file.

## Observed result

The following figures are observations from one older 6 GB Windows CUDA system,
not universal claims:

| Voice path | Before | After |
| --- | ---: | ---: |
| Built-in voice | not retained with the current TTFA definition | TTFA about `2.3 s`; best observed RTF in the `0.4x` range |
| Custom GGUF voice | TTFA above `25 s`; RTF about `2.3` | TTFA about `3–5 s`; RTF about `0.5–0.6` |

Here TTFA means **Time to First Audio**: request start to the first non-silent
PCM chunk received by the client. RTF is total generation time divided by
generated audio duration. Model-related inference memory observed in that setup
was about `2.1 GB`; the Flow cache budget was `1 GB` and was allocated lazily.

See [docs/BENCHMARKS.md](docs/BENCHMARKS.md) for controlled-sample results and
the limitations of these measurements.

## Demo

- [Douyin: 4x faster speech generation without changing model weights](https://v.douyin.com/1i4xnJrCmGs/)
- [Bilibili: 4x! 4x! 4x!](https://www.bilibili.com/video/BV1LSu66eEso/)

## Repository contents

- `patches/`: five patches applied in the order recorded by `UPSTREAM_LOCK.json`;
- `scripts/Get-PatchedCrispASR.ps1`: clone, lock, initialize submodules, and
  apply every patch;
- `scripts/Test-PatchSeries.ps1`: verify the series in a temporary worktree;
- `scripts/Build-WindowsCuda.ps1`: configure and build a Release CUDA runtime;
- `scripts/Measure-Streaming.ps1`: record TTFA, duration, RTF, PCM integrity,
  and an optional output file from a running server;
- `fixtures/`: fixed Chinese and English benchmark texts;
- `docs/`: architecture, benchmark protocol, private voice format, and the
  full optimization history.

No model, voice, audio, private application code, or prebuilt executable is
included.

## Quick start

Prerequisites:

- Git;
- PowerShell 7 or Windows PowerShell 5.1;
- Visual Studio 2022 C++ build tools and a Windows 10/11 SDK;
- CMake and Ninja;
- a CUDA Toolkit supported by the checked-out GGML revision.

Clone and apply the locked patch series:

```powershell
git clone <this-repository-url>
Set-Location cosyvoice3-gguf-streaming
./scripts/Get-PatchedCrispASR.ps1
```

Build for your GPU compute capability. The verified development build used
CUDA 11.8 and architecture `75`; change it for your hardware:

```powershell
./scripts/Build-WindowsCuda.ps1 -CudaArchitectures 75
```

Place the CosyVoice3 GGUF files downloaded from the publisher in one local
directory. With the standard filenames together, CrispASR discovers the Flow,
HiFT, tokenizer, speaker encoder, and voice-bank companions next to the LLM.

Enable the bounded cache before starting the server:

```powershell
$env:CRISPASR_COSYVOICE3_FLOW_STREAM_CACHE = '1'
$env:CRISPASR_COSYVOICE3_FLOW_GPU_CACHE_MB = '1024'

./upstream/CrispASR/build-cuda/bin/crispasr.exe `
  --server --backend cosyvoice3-tts `
  -m C:\path\to\models\cosyvoice3-llm-q4_k.gguf `
  --host 127.0.0.1 --port 5926
```

From a second shell, measure a fixed sample:

```powershell
./scripts/Measure-Streaming.ps1 `
  -TextFile ./fixtures/benchmark-zh.txt `
  -Language zh `
  -Voice fleurs-zh `
  -OutputPcm ./benchmark-results/zh.pcm
```

The request uses `response_format=pcm` and `stream=true`; the output is headerless
mono signed 16-bit little-endian PCM at 24 kHz.

## Patch series

1. `voice-converter-hardening-v0.8.25.patch`
2. `phase0-private-voice-reload-v0.8.25.patch`
3. `unicode-sentence-boundary-v0.8.25.patch`
4. `native-pcm-streaming-v0.8.25.patch`
5. `flow-kv-cache-v0.8.25.patch`

The patches are intentionally locked to CrispASR commit
`6e5bf7ff1de640617726c93a017fd7df855874c4`. Do not silently apply them to a
different revision. Rebase and re-run the full benchmark/correctness matrix
when upgrading upstream.

## Runtime tuning

```text
CRISPASR_COSYVOICE3_STREAM_HOP_TOKENS=75
CRISPASR_COSYVOICE3_STREAM_SECOND_HOP_TOKENS=100
CRISPASR_COSYVOICE3_STREAM_MAX_HOP_TOKENS=400
CRISPASR_COSYVOICE3_STREAM_HOP_GROWTH=4
CRISPASR_COSYVOICE3_FLOW_STREAM_CACHE=1
CRISPASR_COSYVOICE3_FLOW_GPU_CACHE_MB=1024
```

These are engineering defaults from the reported setup. Smaller early hops can
reduce TTFA but increase repeated Flow/HiFT work; larger later hops generally
improve throughput at the cost of coarser delivery. Cache state is scoped to
one sentence and is released on completion, cancellation, or failure.

## Known limitations

- HiFT still reevaluates the accumulated mel prefix;
- very short sentences may complete before the streaming threshold;
- a 1 GB device-cache budget is not appropriate for every GPU;
- F16 cache reuse and length-dependent CUDA kernels can cause small numerical
  drift, so PCM byte equality is not a valid correctness requirement;
- public release binaries and reproducible CI builds are not included yet.

## License and attribution

Original scripts and documentation in this repository are MIT-licensed. The
patches modify MIT-licensed CrispASR source and retain the upstream license
material. CosyVoice3 models and conversions remain under their publishers'
terms. Read [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) before distributing
models, voice banks, or binaries.
