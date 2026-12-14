# Colibri 0.14.0 · build 15

Seleziona il GGUF importato di **Qwen4-35B-A3B** nella pagina **Modelli**. In **Risorse** attiva **Metal sui motori compatibili** e scegli la priorità per Qwen4.

- **Minore energia per token** è la scelta iniziale. Colibri applica la modalità con il minor consumo CPU+GPU misurato per token generato.
- **Massima velocità** applica la modalità con la maggiore velocità di generazione misurata.

Avvia il motore. Dopo la calibrazione del modello, Colibri confronta Metal standard e Metal con keep-alive in quattro processi, nell’ordine standard, keep-alive, keep-alive, standard. Ogni prova genera 160 token. Il Monitor mostra le mediane delle due prove per modalità. Il keep-alive occupa un piccolo gruppo di thread su una seconda coda Metal durante la decodifica e sospende le nuove operazioni dopo 200 ms senza attività di decodifica.

La misura usa macmon per campionare ogni mezzo secondo la potenza CPU e GPU dell’intero Mac. Con meno del 90% di copertura temporale Colibri segnala l’energia indisponibile e usa Metal standard per la priorità energetica. Se una prova fallisce o le risposte greedy differiscono, Colibri avvia il modello con Metal standard.

Il profilo locale in `~/Library/Application Support/ColibriNative/calibrazione/modelli/` conserva entrambe le misure. A motore fermo puoi cambiare priorità e riavviare il modello. Il pulsante **Autocalibrazione** ripete le prove. Per il percorso CPU, disattiva Metal prima di avviare il motore.
