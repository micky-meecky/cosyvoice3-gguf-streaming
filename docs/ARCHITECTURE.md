# Architecture

## Scope

The patch series changes the CosyVoice3 path inside CrispASR. Other TTS
backends keep their existing synthesis and transport behavior. The model
weights, layer count, hidden dimensions, and trained network topology are not
changed.

```text
text
  -> Unicode sentence planner
  -> CosyVoice3 autoregressive speech tokens
  -> stable token prefix + Flow look-ahead
  -> incremental Flow DiT graph
       -> device-resident completed K/V chunks (within budget)
       -> optional host-F16 completed K/V chunks (fallback)
       -> current uncached frames
  -> HiFT accumulated-prefix render
  -> only newly stable PCM samples
  -> chunked HTTP response
```

## Patch boundaries

### Reusable private voice state

A reusable CosyVoice3 voice contains more than a speaker embedding:

- prompt speech tokens;
- a 192-dimensional CAMPPlus speaker embedding;
- reference mel frames;
- the complete conditioning prompt text, including the expected prompt
  boundary.

The reload patch adds an opt-in server route that consumes a constrained opaque
GGUF handle from a configured staging directory and merges the loaded voice into
the in-memory voice table. It rejects arbitrary paths and keeps the previous
table when loading fails. The patch provides a runtime mechanism, not an account
or encryption system; applications remain responsible for authorization,
temporary-file protection, and lifecycle policy.

### Unicode sentence planning

The sentence-boundary patch recognizes Chinese `。！？…` without requiring a
following ASCII space, retains protections for English word-internal punctuation
and decimal points, and submits the final remainder at end of input. It does not
contain phrase-, title-, website-, or benchmark-specific behavior.

### Native PCM streaming

The AR model first accumulates enough speech tokens for a configured hop and
Flow look-ahead. The runtime renders only a stable prefix and invokes a callback
with the new PCM suffix. The final callback flushes the remainder, including the
tail after the last sentence boundary.

The initial implementation deliberately recomputed the complete Flow and HiFT
prefix at every callback. That was useful for proving the callback and seam
semantics, but it reduced throughput.

### Incremental Flow K/V

For this model, a completed static Flow block is 25 speech tokens, or 50 mel
frames at the 1:2 token/mel ratio. Later appends cannot change those completed
keys and values.

The cache spans:

- six Euler steps used by the configured streaming path;
- 22 DiT layers;
- K and V tensors;
- conditional and unconditional CFG branches;
- 1024 hidden dimensions;
- F16 storage.

The theoretical storage per cached mel frame is:

```text
6 * 22 * 2 * 2 * 1024 * 2 bytes
= 1,081,344 bytes
~= 1.03125 MiB per mel frame
```

Incremental graphs also retain global RoPE positions, an attention mask over
all history plus the current static block, and 60 frames of left context for
the two causal kernel-31 position convolutions.

## GPU-first, host fallback

The cache does not reserve its full budget at startup. A completed non-final
append remains in its native device tensor layout only when the complete chunk
fits. After the budget is exhausted or an allocation fails, later chunks use
the host-F16 path; earlier device chunks remain reusable. A final append is not
cached because no later Flow invocation can consume it.

Cache ownership is sentence-scoped. Completion, cancellation, and failure all
release the state. Applications should retain their own sentence-length limit
because host fallback prevents a VRAM failure but does not make cache growth
free.

## Remaining non-incremental work

HiFT still evaluates an accumulated mel prefix. The increasing hop schedule
reduces how frequently this occurs, but a future implementation could carry
HiFT mel/source/speech-offset state across callbacks.
