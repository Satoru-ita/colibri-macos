# Colibri for macOS 0.15.1 · build 17

Select the imported Qwen4 GGUF in **Modelli**, enable Metal and automatic calibration in **Risorse**, then start the engine. The first calibration takes several minutes. Follow its progress in **Monitor**.

* **Minore energia per token** chooses the wait policy with the lowest measured CPU + GPU joules per output token. macmon samples whole-system power. If coverage is insufficient, the engine uses standard waits.
* **Bilanciato** uses Michele’s bounded polling: every 25 µs for up to 3 ms, with GPU keep-alive off.
* **Massima velocità** chooses the wait policy with the highest median decode rate. The candidates are standard waits, bounded polling and a 200 ms keep-alive.

Separately, calibration tests serial expert reads, overlapping reads and optional read-ahead twice each on a longer prompt. It chooses the lowest median native time to first token. The engine checks available RAM before allocating the read-ahead buffer. Read-ahead is eligible only when it actually ran in both trials. The 18 decode trials use a shorter prompt and 160 generated tokens each.

Stop the engine before changing priority; restart to reuse saved measurements for this Mac and model. **Autocalibrazione** refreshes them. A changed binary, model or cache configuration triggers fresh measurements. See [Michele’s prefill patch](https://github.com/JustVugg/colibri/pull/3496).

Calibration prompt: [MichelePiperno · 2,714 tokens](https://github.com/JustVugg/colibri/pull/3496).
