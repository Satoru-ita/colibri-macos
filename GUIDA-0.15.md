# Colibri per macOS 0.15.1 · build 17

Seleziona il GGUF Qwen4 importato in **Modelli**, attiva Metal e la calibrazione automatica in **Risorse**, poi avvia il motore. La prima misura richiede alcuni minuti. In **Monitor** puoi seguirne l’avanzamento.

* **Minore energia per token** sceglie la modalità di attesa con il minor consumo CPU + GPU misurato per token generato. macmon campiona l’intero Mac. Con campioni insufficienti viene usata l’attesa standard.
* **Bilanciato** usa l’attesa di Michele: interroga la GPU ogni 25 µs per un massimo di 3 ms, con keep-alive spento.
* **Massima velocità** sceglie la modalità con la maggiore velocità mediana di generazione tra attesa standard, Bilanciato e keep-alive da 200 ms.

La calibrazione confronta separatamente lettura seriale, letture sovrapposte e prelettura degli esperti. Prova ognuna due volte su un prompt lungo e seleziona il minor tempo mediano al primo token. Il motore controlla la RAM disponibile prima di allocare il buffer. La prelettura può vincere solo se è entrata in funzione in entrambe le prove. Le 18 prove di generazione usano un prompt breve e 160 token ciascuna.

Ferma il motore prima di cambiare priorità e riavvialo per riusare le misure salvate per Mac e modello. Il pulsante **Autocalibrazione** forza nuove misure. Una modifica al binario, al modello o alla configurazione della cache avvia una nuova calibrazione. [Patch di Michele](https://github.com/JustVugg/colibri/pull/3496)

Prompt di calibrazione: [MichelePiperno · 2,714 tokens](https://github.com/JustVugg/colibri/pull/3496).
