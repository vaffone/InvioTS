# InvioTS · Invio Tessera Sanitaria

<img src="icona-ts.svg" width="96" align="right" alt="">

Programma per Windows che prepara e invia al **Sistema Tessera Sanitaria** le spese sanitarie per il **730 precompilato**, partendo dalle fatture elettroniche.

> ⚠️ **Strumento indipendente e non ufficiale, usato a tuo rischio.** Non è un servizio del Ministero dell'Economia e delle Finanze, di Sogei o del Sistema TS. L'autore non risponde di errori, scarti, sanzioni o danni. Leggi l'[esclusione di responsabilità](#esclusione-di-responsabilità).

## Cosa fa

1. **Importa le fatture elettroniche** FatturaPA, in XML o firmate `.p7m`, anche dentro uno zip o in zip annidati.
2. **Controlla i dati** e mostra gli errori da correggere:
   - codici fiscali;
   - tipo di spesa;
   - pagamento tracciato;
   - opposizione;
   - natura IVA;
   - imposta di bollo.

   Lo schema rispettato è `730_precompilata.xsd`.
3. **Crea il file da inviare**, con i codici fiscali cifrati tramite il certificato `SanitelCF.cer`.
4. **Invia direttamente dalla pagina**: inserisci codice fiscale, password e pincode e premi «Invia». La pagina mostra l'esito, il numero di protocollo e la ricevuta PDF.

Tutto resta sul tuo computer:
- le fatture non vengono caricate da nessuna parte, tranne l'invio finale al Sistema TS;
- password e pincode non vengono mai salvati.

## Provalo online

**https://vaffone.github.io/InvioTS/**

La versione online serve a importare le fatture, controllare gli errori e scaricare lo zip. I dati restano nel tuo browser e non vengono caricati da nessuna parte. Per **inviare** direttamente dalla pagina serve invece il programma per Windows: vedi sotto.

## Come si usa

1. Scarica lo zip dell'ultima versione dalla pagina [Releases](../../releases) e scompattalo in una cartella.
2. Doppio clic su **`InvioTS.exe`**. Si apre la pagina nel browser e una finestra nera ridotta a icona: non chiuderla finché usi la pagina.
3. Facoltativo: doppio clic su `Crea icona sul Desktop.bat` per avere l'icona sul Desktop.

La prima volta Windows può mostrare «Windows ha protetto il PC», perché il programma non ha una firma digitale. Clicca «Ulteriori informazioni» e poi «Esegui comunque».

Le istruzioni passo passo sono in [`LEGGIMI.txt`](LEGGIMI.txt).

### Senza l'exe

- Aprendo `Invio Tessera Sanitaria.html` direttamente nel browser puoi preparare e scaricare lo zip, ma non puoi inviarlo dalla pagina.
- Per inviare lo zip scaricato usa `Invia al Sistema TS.bat`.
- Per controllare l'esito di un invio usa `Controlla esito invio.bat`.

## Requisiti

- Windows 10 o 11, che includono già PowerShell 5.1 e .NET Framework 4.
- Le credenziali del Sistema TS di chi invia: codice fiscale, password e pincode.

## File

| File | A cosa serve |
|---|---|
| `Invio Tessera Sanitaria.html` | La pagina: importa, controlla, crea lo zip, invia |
| `server-730.ps1` | Programma locale avviato da `InvioTS.exe`. Ascolta solo su `127.0.0.1` e accetta solo richieste dalla pagina che ha aperto, tramite un token casuale |
| `invio-730.ps1` | Invio e controllo esito da riga di comando, usato dai `.bat` |
| `InvioTS.cs` | Sorgente di `InvioTS.exe`, che avvia `server-730.ps1` |
| `build.bat` | Compila `InvioTS.exe` con il compilatore C# già presente in Windows |
| `SanitelCF.cer` | Certificato pubblico del Sistema TS per cifrare i dati. **Scade il 23/01/2027**: poi va sostituito con quello del kit aggiornato su [sistemats.it](https://sistemats1.sanita.finanze.it/portale/) |

## Compilare l'exe

```
build.bat
```

Crea `InvioTS.exe` con l'icona `icona-ts.ico`.

## Ambiente di test

Il Sistema TS offre un ambiente di prova, con utenze pubbliche fornite nel kit di sviluppo scaricabile da sistemats.it. Per usarlo, nella pagina scegli **Ambiente: Test**, oppure da riga di comando usa `-Ambiente Test`.

## Esclusione di responsabilità

InvioTS è distribuito **gratuitamente e «così com'è»**, senza garanzie di alcun tipo, né esplicite né implicite. Non c'è alcuna garanzia di correttezza, completezza, funzionamento o adeguatezza a uno scopo particolare.

**Chi usa il programma lo fa a proprio esclusivo rischio.** L'utente è l'unico responsabile di:
- la correttezza e completezza dei dati inviati al Sistema Tessera Sanitaria;
- il rispetto delle scadenze e degli obblighi di legge, comprese l'opposizione del paziente e la normativa sulla privacy;
- la custodia delle proprie credenziali;
- il controllo dell'esito di ogni invio e la conservazione delle ricevute.

**L'autore e chi ha contribuito al programma non sono responsabili** di alcun danno, diretto o indiretto, derivante dall'uso o dal mancato funzionamento del programma. Tra questi, a titolo di esempio:
- dati errati, incompleti o duplicati;
- documenti scartati;
- invii mancati o in ritardo;
- sanzioni, contestazioni o richieste dell'Agenzia delle Entrate o di altri enti;
- problemi con i pazienti o con la dichiarazione dei redditi;
- perdite economiche.

Il programma non sostituisce la consulenza di un commercialista, di un consulente del lavoro o di un altro professionista abilitato. Non è un prodotto o servizio del Ministero dell'Economia e delle Finanze, di Sogei, del Sistema Tessera Sanitaria o dell'Agenzia delle Entrate, e non è approvato da loro.

Usando il programma accetti queste condizioni. Se non le accetti, non usarlo.

## Licenza

[MIT](LICENSE): anche la licenza esclude ogni garanzia e responsabilità.
