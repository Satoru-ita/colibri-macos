# PR #1 on a 16 GB Apple M4 Mac mini

Compared the published macOS 0.17.0 arm64 ZIP (Qwen engines b855f03) against the 0.18.0 release candidate built from the PR #1 engine revision 250de8cee0a1. The filesystem cache was under macOS control. Both bundles used the same local weights.

| Median on M4 | 0.17.0 | 0.18.0 | Runs per version |
| --- | ---: | ---: | ---: |
| Qwen3.6, one stream, output tok/s including prefill | 4.83 | 4.82 | 6 |
| Qwen3.6, six simultaneous streams, aggregate output tok/s including prefill | 6.26 | 6.26 | 2 |
| Qwen3.6, last of six streams to emit text, seconds | 23.39 | 23.17 | 2 |
| Qwen4, first nonempty HTTP text, seconds | 23.96 | 23.87 | 2 |
| Qwen4, total HTTP request, seconds | 29.83 | 29.82 | 2 |

Qwen3.6 GS64 used one Metal graph, a 1 GiB expert cache, four OpenMP threads, a 2,048-token context per slot and 32 output tokens per stream. Corresponding output digests matched across both versions and every run.

Qwen4-35B-A3B UD-Q4_K_M used a fresh local server, 22 expert-cache slots per layer, a 10 GB RAM budget, an 8,192-token context, float16 K/V, MTP and Metal read-ahead. Each request reported 2,714 input tokens and 33 output tokens, and returned identical text. System-wide swap-out deltas in the two timed runs were 0/0 pages for 0.17.0 and 0/24,504 for 0.18.0. These measurements reflect the memory available during the run.

The timing table excludes the first pair (suffix -0) because the baseline overlapped the candidate build. The two retained pairs ran in opposite version order. Four additional alternating pairs measured Qwen3.6 single-stream performance. The excluded pair is retained in [the individual results](results.jsonl), including its Qwen4 swap-out deltas of 190,968 and 16,516 pages.

Separate from the fixed-cap comparison, the candidate's actual capacity calibration chose 22 slots after two fresh 2,714-token server runs with zero new swap-outs and then loaded the saved profile. The bundled chat gateway returned “Rome” to each of six simultaneous Qwen3.6 clients and “colibri” to the Qwen4 long-document question. The Swift release-filter tests passed, including tested stable releases, older releases, prereleases and missing assets.
