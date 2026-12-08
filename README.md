# GlassDesk

HUD per gli occhiali RayNeo GT Max collegati all'iPhone: tutto su nero puro (trasparente negli occhiali), informazioni sui bordi e centro libero.

- **In alto**: ora e data, meteo (ora, prossime 8 ore, massime/minime, pioggia, vento, alba e tramonto), crypto in tempo reale con grafico delle ultime 24 ore.
- **In basso**: timer e cronometro, notizie che scorrono (ANSA, ANSA Sicilia, ANSA Tech, Cointelegraph), promemoria con orario, Arcade e impostazioni.
- Tocca il centro vuoto per passare da *tutto* a *solo ora* a *schermo vuoto*.
- **Navigatore a piedi**: freccia grande al centro, distanza e via, voce negli AirPods, vibrazione alle svolte, ricalcolo automatico (OpenStreetMap: Valhalla, OSRM, Photon).
- **Arcade** trasparente a schermo intero (Blocchi, Invasori, Corsia, Serpente, Racchette, Meteore) con gesti da fare senza guardare.

Si apre da Safari e si aggiunge alla schermata Home. Dati: Open-Meteo, Binance (CoinGecko di riserva), feed RSS.

## App nativa (cartella `ios/`)

Versione di GlassDesk come app iPhone: ogni finestra è un vero browser, quindi si apre qualsiasi sito, anche in più finestre affiancate.
Con gli occhiali collegati il desktop va negli occhiali e l'iPhone diventa touchpad e tastiera (oppure "Specchia" per vedere la stessa schermata).

GitHub la compila da solo a ogni modifica: il file `GlassDesk.ipa` si scarica dalla release **app-ios** e si installa con SideStore.
