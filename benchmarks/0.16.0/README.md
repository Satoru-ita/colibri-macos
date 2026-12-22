# Apple M4 Mac mini · native Qwen engines in 0.16.0 versus 0.15.1

Apple M4, 16 GB unified memory, internal SSD. Both app bundles were tested on the same Mac. Each configuration ran twice in new processes, with the version order reversed on the second pass. Filesystem caches were left under macOS control. Values below are medians. These short runs establish functionality and give a local comparison; timing differences can include cache effects.

| Workload | 0.15.1 | 0.16.0 |
| --- | ---: | ---: |
| Qwen3.6, one request, output tok/s including prefill | 4.57 | 4.90 |
| Qwen3.6, six simultaneous requests, aggregate output tok/s including prefill | 6.21 | 6.65 |
| Qwen3.6, last of six streams to emit its first token | 23.30 s | 21.50 s |
| Qwen4, overlapping expert reads, time to first token | 23.98 s | 23.62 s |
| Qwen4, expert read-ahead, time to first token | 18.01 s | 18.01 s |

Qwen3.6 used the GS64 INT4 model, four OpenMP threads, a 1 GiB expert cache, 2,048-token context per slot, approximately 1,015 prompt tokens per request and 32 generated tokens per stream. Six SUBMIT frames were sent to one process before reading any responses. The Metal engine reported one graph and six slots. Every stream returned the same output bytes as its counterpart in the previous release.

Qwen4 used the split UD-Q4_K_M GGUF, the 2,714-token prompt from PR #3496, four OpenMP threads, 40 expert slots per layer, f32 KV, MTP off and 33 greedy output tokens. The read-ahead runs started four readers with a 562 MiB buffer. All eight Qwen4 outputs matched byte-for-byte. The [individual measurements](results.jsonl) include output digests.
