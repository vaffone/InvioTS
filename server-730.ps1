<#
  Invio Tessera Sanitaria - programma locale.
  Apre la pagina nel browser e fa da ponte verso il Sistema TS (il browser da solo non puo' chiamarlo).
  Ascolta solo su 127.0.0.1 e accetta richieste solo dalla pagina che ha aperto (chiave casuale per sessione).
  Password e pincode restano in memoria il tempo della singola chiamata: non vengono scritti da nessuna parte.
#>
[CmdletBinding()]
param(
  [int]$Porta = 8731,
  [string]$HostTest = 'https://invioSS730pTest.sanita.finanze.it',
  [string]$HostProduzione = 'https://invioSS730p.sanita.finanze.it',
  [switch]$NonAprireBrowser
)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$dir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$pagina = Join-Path $dir 'Invio Tessera Sanitaria.html'
$cerPath = Join-Path $dir 'SanitelCF.cer'
foreach ($f in $pagina, $cerPath) { if (-not (Test-Path $f)) { throw "Manca il file: $f" } }
$cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($cerPath)

# Il server di TEST usa la "Sogei Certification Authority Test": accettata solo lei, riconosciuta dall'impronta.
Add-Type -TypeDefinition @'
using System.Net.Security;
using System.Security.Cryptography.X509Certificates;
public static class SogeiTestTrust2 {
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
  public static void Install() { System.Net.ServicePointManager.ServerCertificateValidationCallback = Check; }
}
'@
[SogeiTestTrust2]::Install()

function Protect-Sanitel([string]$v) {
  $b = [Text.Encoding]::UTF8.GetBytes($v.Trim().ToUpper())
  [Convert]::ToBase64String($cert.PublicKey.Key.Encrypt($b, $false))
}
function Get-Tag([string]$xml, [string]$tag) { [regex]::Matches($xml, "<(?:\w+:)?$tag>([^<]*)</(?:\w+:)?$tag>") | ForEach-Object { $_.Groups[1].Value } }
function First($a) { @($a)[0] }
function Invoke-Ts($a, [string]$path, [byte[]]$body, [string]$contentType) {
  $h = if ($a.ambiente -eq 'Test') { $HostTest } else { $HostProduzione }
  $req = [Net.HttpWebRequest]::Create("$h$path")
  $req.Method = 'POST'; $req.ContentType = $contentType; $req.Timeout = 120000
  $req.Headers.Add('Authorization', 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($a.utente):$($a.password)")))
  $req.Headers.Add('SOAPAction', '""'); $req.ContentLength = $body.Length
  $s = $req.GetRequestStream(); $s.Write($body, 0, $body.Length); $s.Close()
  try { $resp = $req.GetResponse() } catch [Net.WebException] {
    if (-not $_.Exception.Response) { throw "Collegamento al Sistema TS non riuscito: $($_.Exception.Message)" }
    $resp = $_.Exception.Response
    if ([int]$resp.StatusCode -eq 401) { $resp.Close(); throw 'Utente o password non accettati dal Sistema TS (HTTP 401).' }
  }
  $ms = New-Object IO.MemoryStream; $resp.GetResponseStream().CopyTo($ms); $resp.Close()
  [Text.Encoding]::UTF8.GetString($ms.ToArray())
}
function Get-Soap([string]$ns, [string]$op, [string]$pin, [string]$prot) {
  [Text.Encoding]::UTF8.GetBytes(@"
<soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:x="$ns"><soapenv:Header/><soapenv:Body><x:$op><DatiInputRichiesta><pinCode>$pin</pinCode><protocollo>$prot</protocollo></DatiInputRichiesta></x:$op></soapenv:Body></soapenv:Envelope>
"@)
}
function Read-Auth($ctx) {
  $raw = $ctx.Request.Headers['X-TS-Auth']
  if (-not $raw) { throw 'Credenziali mancanti.' }
  $a = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($raw)) | ConvertFrom-Json
  $a.utente = ($a.utente -replace '\s', '').ToUpper()
  if (-not $a.utente -or -not $a.password -or -not $a.pin) { throw 'Servono codice fiscale, password e pincode.' }
  if ($a.ambiente -ne 'Test' -and $a.ambiente -ne 'Produzione') { throw 'Ambiente non valido.' }
  $a
}

function Send-Zip($ctx) {
  $a = Read-Auth $ctx
  $nome = $ctx.Request.QueryString['nome']
  if ($nome -notmatch '^[\x20-\x7E]{6,60}$' -or $nome -notmatch '\.zip$') { throw "Nome file non valido: $nome" }
  $ms = New-Object IO.MemoryStream; $ctx.Request.InputStream.CopyTo($ms); $dati = $ms.ToArray()
  if ($dati.Length -lt 22 -or $dati[0] -ne 0x50 -or $dati[1] -ne 0x4B) { throw 'Il file ricevuto non e'' uno zip.' }
  if ($dati.Length -gt 5MB) { throw 'Lo zip supera 5 MB.' }
  $cf = ($a.cf -replace '\s', '').ToUpper()
  if ($cf -notmatch '^[A-Z0-9]{16}$' -and $cf -notmatch '^\d{11}$') { throw "Codice fiscale del proprietario non valido: $cf" }
  $prop = ''
  if ($a.reg) { $prop += "<codiceRegione>$($a.reg)</codiceRegione><codiceAsl>$($a.asl)</codiceAsl><codiceSSA>$($a.ssa)</codiceSSA>" }
  $prop += "<cfProprietario>$cf</cfProprietario>"
  $env = "<soapenv:Envelope xmlns:soapenv=`"http://schemas.xmlsoap.org/soap/envelope/`" xmlns:ejb=`"http://ejb.invioTelematicoSS730p.sanita.finanze.it/`"><soapenv:Header/><soapenv:Body><ejb:inviaFileMtom><nomeFileAllegato>$nome</nomeFileAllegato><pincodeInvianteCifrato>$(Protect-Sanitel $a.pin)</pincodeInvianteCifrato><datiProprietario>$prop</datiProprietario><documento><xop:Include xmlns:xop=`"http://www.w3.org/2004/08/xop/include`" href=`"cid:$nome`"/></documento></ejb:inviaFileMtom></soapenv:Body></soapenv:Envelope>"
  $b = 'MIMEBoundary_' + [Guid]::NewGuid().ToString('N'); $enc = [Text.Encoding]::UTF8
  $head = "--$b`r`nContent-Type: application/xop+xml; charset=UTF-8; type=`"text/xml`"`r`nContent-Transfer-Encoding: 8bit`r`nContent-ID: <root.message@cxf.apache.org>`r`n`r`n$env`r`n--$b`r`nContent-Type: application/zip`r`nContent-Transfer-Encoding: binary`r`nContent-ID: <$nome>`r`n`r`n"
  $out = New-Object IO.MemoryStream
  foreach ($p in @($enc.GetBytes($head), $dati, $enc.GetBytes("`r`n--$b--`r`n"))) { $out.Write($p, 0, $p.Length) }
  $ct = "multipart/related; type=`"application/xop+xml`"; boundary=`"$b`"; start=`"<root.message@cxf.apache.org>`"; start-info=`"text/xml`""
  Write-Host "$(Get-Date -f HH:mm:ss) invio $nome ($($dati.Length) byte) in $($a.ambiente)..."
  $r = Invoke-Ts $a '/InvioTelematicoSS730pMtomWeb/InvioTelematicoSS730pMtomPort' $out.ToArray() $ct
  $codice = First (Get-Tag $r 'codiceEsito')
  if (-not $codice) { throw "Risposta inattesa dal Sistema TS. $(First (Get-Tag $r 'faultstring'))" }
  $res = @{ codice = $codice; descrizione = (First (Get-Tag $r 'descrizioneEsito')); protocollo = (First (Get-Tag $r 'protocollo')) }
  Write-Host "  esito $codice $($res.protocollo)"
  $res
}

function Get-Esito($ctx) {
  $a = Read-Auth $ctx
  $prot = $ctx.Request.QueryString['protocollo']
  if ($prot -notmatch '^\d{6,30}$') { throw 'Numero di protocollo non valido.' }
  $pin = Protect-Sanitel $a.pin
  $r = Invoke-Ts $a '/EsitoStatoInviiWEB/EsitoInvioDatiSpesa730Service' (Get-Soap 'http://esitoinvio.p730.sanita.sogei.it/' 'EsitoInvii' $pin $prot) 'text/xml; charset=UTF-8'
  $neg = First (Get-Tag $r 'codice')
  if ($neg) { return @{ pronto = $false; messaggio = "$neg $((Get-Tag $r 'descrizione') -join ' ')" } }
  $n = @{}; foreach ($t in 'nInviati', 'nAccolti', 'nWarnings', 'nErrori') { $n[$t] = [int](First (Get-Tag $r $t)) }
  $res = @{ pronto = ($n.nInviati -gt 0); stato = (First (Get-Tag $r 'stato')); descrizione = (@(Get-Tag $r 'descrizione') | Select-Object -Last 1); n = $n; protocollo = $prot }
  if (-not $res.pronto) { return $res }
  $cartella = Join-Path $dir 'ricevute'; if (-not (Test-Path $cartella)) { New-Item -ItemType Directory $cartella | Out-Null }
  if ($n.nErrori -gt 0 -or $n.nWarnings -gt 0) {
    $r2 = Invoke-Ts $a '/EsitoStatoInviiWEB/DettaglioErrori730Service' (Get-Soap 'http://dettaglioerrori.p730.sanita.sogei.it/' 'DettaglioErrori' $pin $prot) 'text/xml; charset=UTF-8'
    $csv = First (Get-Tag $r2 'csv')
    if ($csv) { $f = Join-Path $cartella "errori_$prot.csv"; [IO.File]::WriteAllBytes($f, [Convert]::FromBase64String($csv)); $res.errori = $f; $res.erroriB64 = $csv }
  }
  $r3 = Invoke-Ts $a '/Ricevute730ServiceWeb/ricevutePdf' (Get-Soap 'http://ricevutapdf.p730.sanita.sogei.it/' 'RicevutaPdf' $pin $prot) 'text/xml; charset=UTF-8'
  $pdf = First (Get-Tag $r3 'pdf')
  if ($pdf) { $f = Join-Path $cartella "ricevuta_$prot.pdf"; [IO.File]::WriteAllBytes($f, [Convert]::FromBase64String($pdf)); $res.ricevuta = $f; $res.ricevutaB64 = $pdf }
  Write-Host "$(Get-Date -f HH:mm:ss) esito $prot : accolti $($n.nAccolti)/$($n.nInviati), scartati $($n.nErrori)"
  $res
}

function Write-Json($ctx, $obj, [int]$code = 200) {
  $b = [Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Depth 5 -Compress))
  $ctx.Response.StatusCode = $code; $ctx.Response.ContentType = 'application/json; charset=utf-8'
  $ctx.Response.Headers.Add('Cache-Control', 'no-store')
  $ctx.Response.OutputStream.Write($b, 0, $b.Length); $ctx.Response.Close()
}

# ---------- avvio ----------
$token = [Guid]::NewGuid().ToString('N')
$l = New-Object Net.HttpListener
for ($p = $Porta; $p -lt $Porta + 20; $p++) {
  $l = New-Object Net.HttpListener; $l.Prefixes.Add("http://127.0.0.1:$p/")
  try { $l.Start(); break } catch { $l = $null }
}
if (-not $l) { throw 'Nessuna porta libera tra 8731 e 8750.' }
$origine = "http://127.0.0.1:$p"
$url = "$origine/?t=$token"
Write-Host ''
Write-Host '  INVIO TESSERA SANITARIA' -ForegroundColor Cyan
Write-Host "  Pagina aperta nel browser. Se non si apre, copia questo indirizzo nel browser:"
Write-Host "  $url" -ForegroundColor Yellow
Write-Host '  Lascia aperta questa finestra finche'' usi la pagina. Per chiudere: chiudi la finestra.'
Write-Host "  Certificato SanitelCF valido fino al $($cert.NotAfter.ToString('dd/MM/yyyy'))."
Write-Host ''
if (-not $NonAprireBrowser) { Start-Process $url }

while ($l.IsListening) {
  $ctx = $l.GetContext()
  try {
    $path = $ctx.Request.Url.AbsolutePath
    if ($ctx.Request.HttpMethod -eq 'GET' -and ($path -eq '/' -or $path -eq '/index.html')) {
      $b = [IO.File]::ReadAllBytes($pagina)
      $ctx.Response.ContentType = 'text/html; charset=utf-8'; $ctx.Response.Headers.Add('Cache-Control', 'no-store')
      $ctx.Response.OutputStream.Write($b, 0, $b.Length); $ctx.Response.Close(); continue
    }
    if (-not $path.StartsWith('/api/')) { $ctx.Response.StatusCode = 404; $ctx.Response.Close(); continue }
    # solo la pagina aperta da qui: chiave di sessione e stessa origine
    $o = $ctx.Request.Headers['Origin']
    if ($ctx.Request.Headers['X-TS-Token'] -ne $token -or ($o -and $o -ne $origine)) { Write-Json $ctx @{ errore = 'Richiesta non autorizzata.' } 403; continue }
    if ($ctx.Request.HttpMethod -ne 'POST') { Write-Json $ctx @{ errore = 'Metodo non ammesso.' } 405; continue }
    switch ($path) {
      '/api/ping'  { Write-Json $ctx @{ ok = $true; scadenza = $cert.NotAfter.ToString('yyyy-MM-dd') } }
      '/api/invia' { Write-Json $ctx (Send-Zip $ctx) }
      '/api/esito' { Write-Json $ctx (Get-Esito $ctx) }
      default      { Write-Json $ctx @{ errore = 'Non trovato.' } 404 }
    }
  } catch {
    Write-Host "  errore: $($_.Exception.Message)" -ForegroundColor Red
    try { Write-Json $ctx @{ errore = $_.Exception.Message } 400 } catch { }
  }
}
