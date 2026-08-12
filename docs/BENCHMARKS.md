# Benchmarks

## Metrics

- **TTFA (Time to First Audio):** request start to the first non-silent PCM
  sample observed by the client.
- **HTTP body latency:** request start to the first response-body bytes. This
  can be lower than TTFA and should not be presented as audible latency.
- **RTF (real-time factor):** total generation seconds divided by generated
  audio seconds. Values below 1 mean faster-than-real-time generation.

The included measurement script records all three boundaries available at the
HTTP client. It does not measure sound-device buffering or the speaker's
physical onset.

## Observations from the development system

One older Windows CUDA system with 6 GB of dedicated memory produced the
following application observations:

| Voice path | TTFA | RTF |
| --- | ---: | ---: |
| Built-in | about `2.3 s` | best observations in the `0.4x` range |
| Custom GGUF | about `3–5 s` | commonly about `0.5–0.6` |

The early custom-voice baseline was above 25 seconds to first audio with RTF
around 2.3. The current custom-voice throughput is therefore roughly 3.8 to
4.6 times the baseline. Model-related inference memory observed on that system
was about 2.1 GB. These are local observations rather than guarantees.

## Controlled samples retained during development

| Candidate | Chinese, 18.56 s audio | English, 12.44 s audio |
| --- | ---: | ---: |
| Full-prefix replay, hop schedule `75 -> 100 -> 200` | first PCM `2.86 s`, RTF `1.09` | not retained |
| Host-F16 Flow K/V, schedule `75 -> 100 -> 400` | first PCM `3.07–3.09 s`, RTF `0.646–0.667` | first PCM `2.45 s`, RTF `0.653` |

The GPU-first candidate passed product listening tests, but a controlled
same-build host/GPU A/B with automated peak-VRAM capture is still pending.

## Reproduction protocol

For a meaningful comparison, hold these constant:

- source commit and patch series;
- model filenames and SHA-256 hashes;
- text bytes, language, voice, reference length, and seed;
- hop schedule and cache budget;
- cold or warm process/model state;
- GPU, driver, CUDA toolkit, and build flags.

Run at least:

1. the fixed Chinese paragraph;
2. the fixed English paragraph;
3. a sentence shorter than the first streaming threshold;
4. built-in and custom voice states;
5. a long sentence that exceeds the device-cache budget;
6. a cancelled request immediately followed by a normal request.

Correctness acceptance should include full final words, stable timbre, no
audible seam pop, a decaying tail, a valid even PCM byte count, and complete
state cleanup after cancellation. F16 reuse and length-dependent CUDA kernels
can cause small numerical differences, so byte-for-byte PCM equality is not an
appropriate requirement.

Windows Task Manager's `3D` graph is only a visual hint. Use end-to-end timing,
NVML, Nsight Systems, or another CUDA-aware profiler for comparisons.
