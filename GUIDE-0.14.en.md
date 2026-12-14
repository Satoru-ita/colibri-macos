# Colibri for macOS 0.14.0 · build 15

## Choose a Qwen4 Metal profile

1. Open **Modelli** (Models) and select your imported **Qwen4-35B-A3B** GGUF model.
2. Open **Risorse** (Resources) and enable **Metal sui motori compatibili** (Metal on supported engines).
3. Choose a priority and start the engine.

| Priority in the app | What Colibri selects |
| --- | --- |
| **Minore energia per token** (Lower energy per token, the default) | The mode with the lowest measured CPU and GPU energy per generated token. |
| **Massima velocità** (Maximum speed) | The mode with the highest measured token generation rate. |

## Read the calibration results

After calibrating the model, Colibri compares standard Metal with Metal keep-alive. It starts four separate processes in this order: standard, keep-alive, keep-alive, standard. Each generates 160 tokens. Open **Monitor** to see the median of the two trials for each mode.

During decoding, keep-alive runs a small group of GPU threads on a second Metal command queue. After 200 ms without decoding activity, it stops submitting new work.

Colibri uses macmon to sample CPU and GPU power across the whole Mac every half second. If samples cover less than 90% of the measurement interval, Colibri marks energy as unavailable and selects standard Metal for the energy-saving profile. If a trial fails or greedy decoding produces different responses across trials, Colibri starts the model with standard Metal.

## Switch profiles or repeat the benchmark

Stop the engine, change the priority in **Risorse**, then restart the model. Colibri reuses the measurements saved for that Mac and model in `~/Library/Application Support/ColibriNative/calibrazione/modelli/`.

To take fresh measurements, click **Autocalibrazione** (Recalibrate). To run on the CPU, turn off Metal before starting the engine.
