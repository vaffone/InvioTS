<#
  Invio dati spese sanitarie 730 al Sistema TS (web service asincrono MTOM)
  e recupero di esito, dettaglio errori (CSV) e ricevuta (PDF).

  ESEMPI
    # Prova in ambiente di test con le utenze del kit
    .\invio-730.ps1 -Zip .\spese.zip -UtenzeTest .\utenze-test\UtenzeTestMedico.txt

    # Solo controllo di un invio gia' fatto (test)
    .\invio-730.ps1 -Protocollo 26121612345678901 -UtenzeTest .\utenze-test\UtenzeTestMedico.txt

    # Produzione: chiede utente, password e pincode (non vengono salvati)
    .\invio-730.ps1 -Zip .\spese.zip -Ambiente Produzione -CfProprietario RSSMRA80A01H501U

  Per una struttura aggiungere -Regione 160 -Asl 905 -Ssa 000000.
  Il cfProprietario e i dati struttura devono coincidere con quelli dentro l'XML dello zip.
#>
[CmdletBinding()]
param(
  [string]$Zip,
  [ValidateSet('Test','Produzione')][string]$Ambiente = 'Test',
  [string]$UtenzeTest,
  [string]$CfProprietario,
  [string]$Regione, [string]$Asl, [string]$Ssa,
  [string]$Protocollo,
  [string]$Cer,
  [int]$AttesaSecondi = 20
)
$ErrorActionPreference = 'Stop'
$dir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
if (-not $Cer) { $Cer = Join-Path $dir 'SanitelCF.cer' }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$host730 = if ($Ambiente -eq 'Test') { 'https://invioSS730pTest.sanita.finanze.it' } else { 'https://invioSS730p.sanita.finanze.it' }

# Il server di TEST usa un certificato della "Sogei Certification Authority Test", che Windows non conosce.
# Solo in test accettiamo quella CA, riconosciuta dall'impronta esatta; ogni altro errore del certificato
# (nome sbagliato, scaduto, CA diversa) resta bloccante. La produzione usa un certificato pubblico normale.
if ($Ambiente -eq 'Test') {
  Add-Type -TypeDefinition @'
using System.Net.Security;
using System.Security.Cryptography.X509Certificates;
public static class SogeiTestTrust {
  public const string Root = "AE1D153C20316E06C03D558DD552DFB6C2080F42";
  public static bool Check(object s, X509Certificate c, X509Chain ch, SslPolicyErrors e) {
    if (e == SslPolicyErrors.None) return true;
    if (e != SslPolicyErrors.RemoteCertificateChainErrors || ch == null || ch.ChainElements.Count < 2) return false;
    X509ChainElement root = ch.ChainElements[ch.ChainElements.Count - 1];
    if (root.Certificate.Thumbprint != Root) return false;
    foreach (X509ChainElement el in ch.ChainElements)
      foreach (X509ChainStatus st in el.ChainElementStatus)
        if (st.Status != X509ChainStatusFlags.UntrustedRoot && st.Status != X509ChainStatusFlags.NoError) return false;
    return true;
  }
  public static void Install() {
    System.Net.ServicePointManager.ServerCertificateValidationCallback = Check;
  }
}
'@
  [SogeiTestTrust]::Install()
}

# ---------- cifratura SanitelCF (RSA PKCS#1 v1.5 + Base64) ----------
if (-not (Test-Path $Cer)) { throw "Certificato non trovato: $Cer" }
$cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2((Resolve-Path $Cer).Path)
if ($cert.NotAfter -lt (Get-Date)) { throw "Il certificato SanitelCF e' scaduto il $($cert.NotAfter.ToString('dd/MM/yyyy')): scarica il kit aggiornato da sistemats.it" }
$giorni = [int]($cert.NotAfter - (Get-Date)).TotalDays
if ($giorni -lt 60) { Write-Warning "Il certificato SanitelCF scade tra $giorni giorni ($($cert.NotAfter.ToString('dd/MM/yyyy')))." }
function Protect-Sanitel([string]$v) {
  $v = $v.Trim()
  if ($v.Length -gt 16) { return $v }   # gia' cifrato
  $b = [Text.Encoding]::UTF8.GetBytes($v.ToUpper())
  [Convert]::ToBase64String($cert.PublicKey.Key.Encrypt($b, $false))
}

# ---------- controllo dello zip prima di chiedere le password ----------
if (-not $Protocollo) {
  if (-not $Zip) {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = 'Scegli lo zip da inviare al Sistema TS (quello scaricato da Invio Tessera Sanitaria)'
    $dlg.Filter = 'File zip (*.zip)|*.zip'
    $dlg.InitialDirectory = $dir
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { Write-Host 'Nessun file scelto: niente da inviare.'; return }
    $Zip = $dlg.FileName
  }
  if (-not (Test-Path $Zip)) {
    $trovati = Get-ChildItem (Join-Path $env:USERPROFILE 'Downloads'), (Join-Path $env:USERPROFILE 'Desktop'), (Join-Path $env:USERPROFILE 'OneDrive\Desktop') -Filter '*.zip' -ErrorAction SilentlyContinue |
      Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-2) } | Sort-Object LastWriteTime -Descending | Select-Object -First 5 -ExpandProperty FullName
    $msg = "Non trovo lo zip: $Zip (cartella attuale: $((Get-Location).Path))."
    if ($trovati) { $msg += "`nZip recenti trovati:`n  " + ($trovati -join "`n  ") + "`nSpostalo qui oppure passa il percorso completo a -Zip." }
    throw $msg
  }
  # riepilogo di cosa c'e' nello zip, prima di qualsiasi password
  Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
  $zr = [IO.Compression.ZipFile]::OpenRead((Resolve-Path $Zip).Path)
  try {
    $ent = $zr.Entries | Where-Object { $_.Name -like '*.xml' } | Select-Object -First 1
    if (-not $ent) { throw "Lo zip $Zip non contiene un file XML: non e' un file scaricato da Invio Tessera Sanitaria." }
    $sr = New-Object IO.StreamReader($ent.Open()); $px = [xml]$sr.ReadToEnd(); $sr.Close()
  } finally { $zr.Dispose() }
  if ($px.DocumentElement.LocalName -ne 'precompilata') { throw "Lo zip $Zip contiene fatture elettroniche, non il file per il Sistema TS: caricalo in Invio Tessera Sanitaria e usa lo zip che scarica." }
  $dd = @($px.SelectNodes('//documentoSpesa')); $ops = @{}; $tipi = @{}
  foreach ($d in $dd) { $o = $d.SelectSingleNode('flagOperazione').InnerText; $ops[$o] = 1 + $ops[$o]
    foreach ($v in $d.SelectNodes('voceSpesa')) { $k = $v.SelectSingleNode('tipoSpesa').InnerText; $tipi[$k] = [decimal]$tipi[$k] + [decimal]$v.SelectSingleNode('importo').InnerText } }
  $nomiOp = @{ I = 'inserimenti'; V = 'variazioni'; C = 'cancellazioni'; R = 'rimborsi' }
  Write-Host ''
  Write-Host "File: $((Resolve-Path $Zip).Path)" -ForegroundColor Cyan
  Write-Host ("Documenti: {0}  ({1})" -f $dd.Count, (($ops.GetEnumerator() | ForEach-Object { "$($_.Value) $($nomiOp[$_.Key])" }) -join ', ')) -ForegroundColor Cyan
  Write-Host ("Importi:   {0}" -f (($tipi.GetEnumerator() | Sort-Object Name | ForEach-Object { '{0} {1:N2}' -f $_.Key, $_.Value }) -join '   ')) -ForegroundColor Cyan
  Write-Host ''
}
if ($CfProprietario) {
  $CfProprietario = ($CfProprietario -replace '\s', '').ToUpper()
  if ($CfProprietario -notmatch '^[A-Z0-9]{16}$' -and $CfProprietario -notmatch '^\d{11}$') {
    throw "-CfProprietario non valido: '$CfProprietario' ha $($CfProprietario.Length) caratteri. Scrivi il TUO codice fiscale (16 caratteri), senza spazi e senza virgolette, al posto di TUO_CODICE_FISCALE."
  }
}

# ---------- credenziali ----------
if ($Ambiente -eq 'Test') {
  if (-not $UtenzeTest) { throw 'In test indica -UtenzeTest con il file UtenzeTest*.txt del kit.' }
  $righe = Get-Content $UtenzeTest
  function Get-Campo($nome) { ($righe | Where-Object { $_ -match "^\s*$nome\s*:" } | Select-Object -First 1) -replace "^\s*$nome\s*:\s*", '' }
  $utente = (Get-Campo 'User').Trim()
  $password = (Get-Campo 'Password').Trim()
  $pin = (Get-Campo 'Pincode').Trim()
  if (-not $utente -or -not $password -or -not $pin) { throw "Nel file $UtenzeTest non trovo User, Password e Pincode." }
  if (-not $CfProprietario) { $CfProprietario = $utente }
} else {
  # tutto nella finestra nera: niente finestrelle che finiscono dietro le altre.
  # Dopo la scelta del file riportiamo in primo piano questa finestra.
  try {
    Add-Type -Namespace W730 -Name Con -MemberDefinition '[DllImport("kernel32.dll")] public static extern System.IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool SetForegroundWindow(System.IntPtr h); [DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr h, int c);' -ErrorAction Stop
    $hw = [W730.Con]::GetConsoleWindow(); [void][W730.Con]::ShowWindow($hw, 9); [void][W730.Con]::SetForegroundWindow($hw)
  } catch { }
  Write-Host 'Scrivi ora le credenziali QUI, in questa finestra (password e pincode non si vedono mentre scrivi).' -ForegroundColor Green
  while (-not $CfProprietario) {
    $v = ((Read-Host 'Tuo codice fiscale (lo stesso messo come cfProprietario in Invio Tessera Sanitaria)') -replace '\s', '').ToUpper()
    if ($v -match '^[A-Z0-9]{16}$' -or $v -match '^\d{11}$') { $CfProprietario = $v } else { Write-Host 'Codice fiscale non valido: 16 caratteri, senza spazi.' -ForegroundColor Red }
  }
  $utente = Read-Host "Utente Sistema TS (premi solo Invio per $CfProprietario)"
  if (-not $utente) { $utente = $CfProprietario }
  $utente = ($utente -replace '\s', '').ToUpper()
  $spw = Read-Host 'Password Sistema TS' -AsSecureString
  $password = (New-Object System.Net.NetworkCredential('', $spw)).Password
  if (-not $utente -or -not $password) { Write-Host 'Utente o password mancanti: annullato.'; return }
  $sp = Read-Host 'Pincode' -AsSecureString
  $pin = (New-Object System.Net.NetworkCredential('', $sp)).Password
  if (-not $CfProprietario) { $CfProprietario = $utente }
  if (-not $Protocollo) {
    Write-Host "ATTENZIONE: invio in PRODUZIONE come $utente. Invio reale, non annullabile se non con un nuovo file di variazione o cancellazione." -ForegroundColor Yellow
    $ok = Read-Host 'Scrivi SI per continuare'
    if ($ok -ne 'SI') { Write-Host 'Annullato.'; return }
  }
}
$pinCifrato = Protect-Sanitel $pin
$auth = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("${utente}:${password}"))

function Invoke-Ts([string]$path, [byte[]]$body, [string]$contentType) {
  $req = [Net.HttpWebRequest]::Create("$host730$path")
  $req.Method = 'POST'; $req.ContentType = $contentType; $req.Timeout = 120000
  $req.Headers.Add('Authorization', $auth); $req.Headers.Add('SOAPAction', '""')
  $req.ContentLength = $body.Length
  $s = $req.GetRequestStream(); $s.Write($body, 0, $body.Length); $s.Close()
  try { $resp = $req.GetResponse() } catch [Net.WebException] {
    if (-not $_.Exception.Response) { throw }
    $resp = $_.Exception.Response
    if ([int]$resp.StatusCode -eq 401) { throw 'HTTP 401: utente o password non accettati.' }
  }
  $ms = New-Object IO.MemoryStream; $resp.GetResponseStream().CopyTo($ms); $resp.Close()
  [Text.Encoding]::UTF8.GetString($ms.ToArray())
}
function Get-Tag([string]$xml, [string]$tag) { $m = [regex]::Matches($xml, "<(?:\w+:)?$tag>([^<]*)</(?:\w+:)?$tag>"); $m | ForEach-Object { $_.Groups[1].Value } }
function Get-Soap([string]$ns, [string]$op, [string]$prot) {
@"
<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:x="$ns">
 <soapenv:Header/>
 <soapenv:Body><x:$op><DatiInputRichiesta><pinCode>$pinCifrato</pinCode><protocollo>$prot</protocollo></DatiInputRichiesta></x:$op></soapenv:Body>
</soapenv:Envelope>
"@
}
$outDir = if ($Zip) { Split-Path -Parent (Resolve-Path $Zip).Path } else { (Get-Location).Path }

# ---------- 1. invio ----------
if (-not $Protocollo) {
  if (-not $Zip -or -not (Test-Path $Zip)) { throw 'Indica -Zip con il file scaricato da Invio Tessera Sanitaria (o -Protocollo per controllare un invio).' }
  $zipPath = (Resolve-Path $Zip).Path; $nome = Split-Path -Leaf $zipPath
  if ($nome -notmatch '^[\x20-\x7E]{6,60}$' -or $nome -notmatch '\.zip$') { throw "Nome file non valido per il Sistema TS: $nome (6-60 caratteri, .zip)" }
  $dati = [IO.File]::ReadAllBytes($zipPath)
  if ($dati.Length -gt 5MB) { throw 'Lo zip supera 5 MB.' }
  $prop = @()
  if ($Regione) { $prop += "<codiceRegione>$Regione</codiceRegione><codiceAsl>$Asl</codiceAsl><codiceSSA>$Ssa</codiceSSA>" }
  # Nella busta SOAP il cfProprietario va IN CHIARO (come nei progetti SoapUI del kit); cifrato solo nell'XML dello zip.
  if ($CfProprietario) {
    if ($CfProprietario.Trim().Length -gt 16) { throw 'Passa -CfProprietario in chiaro (16 caratteri): nella busta SOAP non va cifrato.' }
    $prop += "<cfProprietario>$($CfProprietario.Trim().ToUpper())</cfProprietario>"
  }
  $env = @"
<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ejb="http://ejb.invioTelematicoSS730p.sanita.finanze.it/">
 <soapenv:Header/>
 <soapenv:Body><ejb:inviaFileMtom>
  <nomeFileAllegato>$nome</nomeFileAllegato>
  <pincodeInvianteCifrato>$pinCifrato</pincodeInvianteCifrato>
  <datiProprietario>$($prop -join '')</datiProprietario>
  <documento><xop:Include xmlns:xop="http://www.w3.org/2004/08/xop/include" href="cid:$nome"/></documento>
 </ejb:inviaFileMtom></soapenv:Body>
</soapenv:Envelope>
"@
  $b = 'MIMEBoundary_' + [Guid]::NewGuid().ToString('N')
  $enc = [Text.Encoding]::UTF8
  $head = "--$b`r`nContent-Type: application/xop+xml; charset=UTF-8; type=`"text/xml`"`r`nContent-Transfer-Encoding: 8bit`r`nContent-ID: <root.message@cxf.apache.org>`r`n`r`n$env`r`n--$b`r`nContent-Type: application/zip`r`nContent-Transfer-Encoding: binary`r`nContent-ID: <$nome>`r`n`r`n"
  $tail = "`r`n--$b--`r`n"
  $ms = New-Object IO.MemoryStream
  foreach ($p in @($enc.GetBytes($head), $dati, $enc.GetBytes($tail))) { $ms.Write($p, 0, $p.Length) }
  $ct = "multipart/related; type=`"application/xop+xml`"; boundary=`"$b`"; start=`"<root.message@cxf.apache.org>`"; start-info=`"text/xml`""
  Write-Host "Invio di $nome ($($dati.Length) byte) a $Ambiente..."
  $r = Invoke-Ts '/InvioTelematicoSS730pMtomWeb/InvioTelematicoSS730pMtomPort' $ms.ToArray() $ct
  $codice = Get-Tag $r 'codiceEsito' | Select-Object -First 1
  $Protocollo = Get-Tag $r 'protocollo' | Select-Object -First 1
  $descr = Get-Tag $r 'descrizioneEsito' | Select-Object -First 1
  if (-not $codice) { $f = Get-Tag $r 'faultstring'; throw "Risposta inattesa dal servizio. $f" }
  Write-Host "Esito invio: $codice - $descr"
  if ($codice -ne '000') { Write-Host 'Invio non accolto: nessun protocollo da controllare.' -ForegroundColor Red; return }
  Write-Host "Protocollo: $Protocollo" -ForegroundColor Green
  Write-Host "Attendo $AttesaSecondi secondi prima di chiedere l'esito dell'elaborazione..."
  Start-Sleep -Seconds $AttesaSecondi
}

# ---------- 2. esito ----------
$r = Invoke-Ts '/EsitoStatoInviiWEB/EsitoInvioDatiSpesa730Service' $([Text.Encoding]::UTF8.GetBytes((Get-Soap 'http://esitoinvio.p730.sanita.sogei.it/' 'EsitoInvii' $Protocollo))) 'text/xml; charset=UTF-8'
$neg = Get-Tag $r 'codice'
if ($neg) { Write-Host "Esito non disponibile: $neg $((Get-Tag $r 'descrizione') -join ' ')" -ForegroundColor Yellow; Write-Host "Riprova piu' tardi con: -Protocollo $Protocollo"; return }
$stato = Get-Tag $r 'stato' | Select-Object -First 1
$n = @{}; foreach ($t in 'nInviati','nAccolti','nWarnings','nErrori') { $n[$t] = [int](Get-Tag $r $t | Select-Object -First 1) }
Write-Host ("Stato {0}: {1}" -f $stato, ((Get-Tag $r 'descrizione' | Select-Object -Last 1)))
Write-Host ("Documenti inviati {0}, accolti {1}, con avvisi {2}, scartati {3}" -f $n.nInviati, $n.nAccolti, $n.nWarnings, $n.nErrori)
if ($n.nInviati -eq 0) { Write-Host "Elaborazione non ancora conclusa: riprova piu' tardi con -Protocollo $Protocollo"; return }

# ---------- 3. errori (CSV) e ricevuta (PDF) ----------
if ($n.nErrori -gt 0 -or $n.nWarnings -gt 0) {
  $r = Invoke-Ts '/EsitoStatoInviiWEB/DettaglioErrori730Service' $([Text.Encoding]::UTF8.GetBytes((Get-Soap 'http://dettaglioerrori.p730.sanita.sogei.it/' 'DettaglioErrori' $Protocollo))) 'text/xml; charset=UTF-8'
  $csv = Get-Tag $r 'csv' | Select-Object -First 1
  if ($csv) { $f = Join-Path $outDir "errori_$Protocollo.csv"; [IO.File]::WriteAllBytes($f, [Convert]::FromBase64String($csv)); Write-Host "Dettaglio errori: $f" -ForegroundColor Yellow }
}
$r = Invoke-Ts '/Ricevute730ServiceWeb/ricevutePdf' $([Text.Encoding]::UTF8.GetBytes((Get-Soap 'http://ricevutapdf.p730.sanita.sogei.it/' 'RicevutaPdf' $Protocollo))) 'text/xml; charset=UTF-8'
$pdf = Get-Tag $r 'pdf' | Select-Object -First 1
if ($pdf) { $f = Join-Path $outDir "ricevuta_$Protocollo.pdf"; [IO.File]::WriteAllBytes($f, [Convert]::FromBase64String($pdf)); Write-Host "Ricevuta: $f" -ForegroundColor Green }
else { Write-Host "Ricevuta non ancora disponibile: riprova con -Protocollo $Protocollo" }
