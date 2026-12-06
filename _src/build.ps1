# Builds the multilingual site from _src/template.html + _src/i18n/<lang>.json
#   Spanish -> /index.html and /gracias.html   (main address, fallback language)
#   uk, en, de, ru -> /<lang>/index.html and /<lang>/gracias.html
# Run:  powershell -ExecutionPolicy Bypass -File _src\build.ps1
$ErrorActionPreference = 'Stop'
$src  = $PSScriptRoot
$root = Split-Path -Parent $src
$utf8 = New-Object System.Text.UTF8Encoding($false)

# Order = order in the language switcher and sitemap (Ukrainian first)
$langs = @('uk', 'es', 'en', 'de', 'ru')

$redirect = @'
  <script>
  /* Open the site in the visitor's language. Runs only on the main address. */
  (function(){try{
    var s=['uk','es','en','de','ru'], t=null;
    try{ t=localStorage.getItem('va-lang'); }catch(e){}
    if(!t){
      if(/bot|crawl|spider|slurp|preview|lighthouse/i.test(navigator.userAgent)) return;
      var l=navigator.languages||[navigator.language||''];
      for(var i=0;i<l.length;i++){ var c=String(l[i]).slice(0,2).toLowerCase(); if(c==='ua') c='uk'; if(s.indexOf(c)>-1){ t=c; break; } }
    }
    if(t && t!=='es' && s.indexOf(t)>-1){ location.replace('/'+t+'/'+location.search+location.hash); }
  }catch(e){}})();
  </script>
'@

function Read-Text($path) { [IO.File]::ReadAllText($path, $utf8) }
function Write-Text($path, $text) {
  $dir = Split-Path -Parent $path
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
  [IO.File]::WriteAllText($path, $text, $utf8)
}

function Fill($template, $vars, $name) {
  $missing = New-Object System.Collections.Generic.List[string]
  $out = [regex]::Replace($template, '\{\{(\w+)\}\}', {
    param($m)
    $k = $m.Groups[1].Value
    if ($vars.ContainsKey($k)) { return [string]$vars[$k] }
    $missing.Add($k) | Out-Null
    return $m.Value
  })
  if ($missing.Count) { throw "$name is missing keys: $(($missing | Sort-Object -Unique) -join ', ')" }
  return $out
}

$config = Read-Text (Join-Path $src 'config.json') | ConvertFrom-Json
$page   = Read-Text (Join-Path $src 'template.html')
$thanks = Read-Text (Join-Path $src 'gracias-template.html')

$allVars = @{}
foreach ($lang in $langs) {
  $vars = @{}
  foreach ($p in $config.PSObject.Properties) { $vars[$p.Name] = $p.Value }
  # <lang>.json plus any <lang>-*.json (extra texts, e.g. <lang>-more.json)
  $files = @(Join-Path $src "i18n\$lang.json") + @(Get-ChildItem (Join-Path $src 'i18n') -Filter "$lang-*.json" | ForEach-Object { $_.FullName })
  foreach ($f in $files) {
    $json = Read-Text $f | ConvertFrom-Json
    foreach ($p in $json.PSObject.Properties) { $vars[$p.Name] = $p.Value }
  }
  $isMain = ($lang -eq 'es')
  $vars['path'] = if ($isMain) { '/' } else { "/$lang/" }
  $vars['redirect_script'] = if ($isMain) { $redirect } else { '' }
  $outDir = if ($isMain) { $root } else { Join-Path $root $lang }
  foreach ($sid in 'manicure', 'pedicure', 'extensions', 'facial') { $vars["sp_link_$sid"] = "$($vars['path'])$($vars["sp_$($sid)_slug"])/" }

  Write-Text (Join-Path $outDir 'index.html')   (Fill $page   $vars "$lang/index")
  Write-Text (Join-Path $outDir 'gracias.html') (Fill $thanks $vars "$lang/gracias")
  "built $($vars['path'])"
  $allVars[$lang] = $vars
}

# Service pages: one page per main service in every language, e.g. /manicura-palma/ and /en/manicure-palma/
$services = @(
  @{ id='manicure';   n='1'; es='Manicura';          img='ai-manicura.jpg'; min=35; fq='faq_q5'; fa='faq_a5'; fq2='faq_q7'; fa2='faq_a7' },
  @{ id='pedicure';   n='2'; es='Pedicura';          img='ai-pedicura.jpg'; min=55; fq='faq_q6'; fa='faq_a6'; fq2='faq_q7'; fa2='faq_a7' },
  @{ id='extensions'; n='3'; es='Extensión de Uñas'; img='work-unas-rojas.jpg';     min=70; fq='faq_q8'; fa='faq_a8'; fq2='faq_q9'; fa2='faq_a9' },
  @{ id='facial';     n='7'; es='Tratamientos faciales'; book=''; img='limpieza.jpg'; min=55; fq='sp_facial_fq'; fa='sp_facial_fa'; fq2='faq_q9'; fa2='faq_a9'; multi=@('7','6','8','5') }
)
$langName = @{ uk='UA · Українська'; es='ES · Español'; en='EN · English'; de='DE · Deutsch'; ru='RU · Русский' }
$svcTpl = Read-Text (Join-Path $src 'service-template.html')
$svcUrls = New-Object System.Collections.Generic.List[object]
function SvcPath($l, $id) { $s = $allVars[$l]["sp_$($id)_slug"]; if ($l -eq 'es') { "/$s/" } else { "/$l/$s/" } }
foreach ($svc in $services) {
  $id = $svc.id
  $alts = ($langs | ForEach-Object { "  <link rel=`"alternate`" hreflang=`"$_`" href=`"https://vabeauty.studio$(SvcPath $_ $id)`" />" }) -join "`n"
  $alts += "`n  <link rel=`"alternate`" hreflang=`"x-default`" href=`"https://vabeauty.studio$(SvcPath 'es' $id)`" />"
  $svcUrls.Add(@{ id = $id }) | Out-Null
  foreach ($lang in $langs) {
    $v = $allVars[$lang].Clone()
    $v['sp_path']        = SvcPath $lang $id
    $v['sp_alternates']  = $alts
    $v['sp_switcher']    = ($langs | ForEach-Object { "        <a href=`"$(SvcPath $_ $id)`" hreflang=`"$_`" lang=`"$_`" data-lang=`"$_`">$($langName[$_])</a>" }) -join "`n"
    $v['sp_title']       = $v["sp_$($id)_title"]
    $v['sp_desc']        = $v["sp_$($id)_desc"]
    $v['sp_h1']          = $v["sp_$($id)_h1"]
    $v['sp_intro']       = $v["sp_$($id)_intro"]
    $v['sp_img']         = $svc.img
    $v['sp_minprice']    = $svc.min
    $v['sp_service_es']  = $svc.es
    $v['sp_service_url'] = if ($svc.ContainsKey('book')) { $svc.book } else { [uri]::EscapeDataString($svc.es) }
    $v['sp_price']       = $v["svc$($svc.n)_price"]
    $v['sp_list']        = if ($svc.multi) { ($svc.multi | ForEach-Object { "<li><b>$($v["svc$($_)_title"])</b> · $($v["svc$($_)_price"])<ul>$($v["svc$($_)_list"])</ul></li>" }) -join '' } else { $v["svc$($svc.n)_list"] }
    $v['sp_fq1'] = $v[$svc.fq];  $v['sp_fa1'] = $v[$svc.fa]
    $v['sp_fq2'] = $v[$svc.fq2]; $v['sp_fa2'] = $v[$svc.fa2]
    $v['sp_links'] = (($services | Where-Object { $_.id -ne $id } | ForEach-Object {
      "        <li><a href=`"$(SvcPath $lang $_.id)`">$($v["sp_$($_.id)_h1"])</a></li>" }) +
      "        <li><a href=`"$($v['path'])#services`">$($v['services_heading'])</a></li>") -join "`n"
    $out = Join-Path $root ($v['sp_path'].Trim('/') -replace '/', '\')
    Write-Text (Join-Path $out 'index.html') (Fill $svcTpl $v "$lang/$id")
  }
  "built service pages: $id"
}

# Legal notice + privacy page (Spanish) from config.json owner details
$legalVars = @{ 'legal_date' = (Get-Date -Format 'dd/MM/yyyy') }
foreach ($p in $config.PSObject.Properties) { $legalVars[$p.Name] = $p.Value }
Write-Text (Join-Path $root 'legal.html') (Fill (Read-Text (Join-Path $src 'legal-template.html')) $legalVars 'legal')
"built /legal.html"
if ($config.owner_nie -notmatch '^[XYZ]\d{7}[A-Z]$') { Write-Warning "owner_nie is not a confirmed NIE yet - do not publish legal.html" }

# sitemap.xml with language alternates
$alt = ($langs | ForEach-Object {
  $u = if ($_ -eq 'es') { 'https://vabeauty.studio/' } else { "https://vabeauty.studio/$_/" }
  "    <xhtml:link rel=`"alternate`" hreflang=`"$_`" href=`"$u`"/>"
}) -join "`n"
$alt += "`n    <xhtml:link rel=`"alternate`" hreflang=`"x-default`" href=`"https://vabeauty.studio/`"/>"
$today = Get-Date -Format 'yyyy-MM-dd'
$urls = ($langs | ForEach-Object {
  $u = if ($_ -eq 'es') { 'https://vabeauty.studio/' } else { "https://vabeauty.studio/$_/" }
  "  <url>`n    <loc>$u</loc>`n    <lastmod>$today</lastmod>`n$alt`n  </url>"
}) -join "`n"
foreach ($svc in $services) {
  $sAlt = ($langs | ForEach-Object { "    <xhtml:link rel=`"alternate`" hreflang=`"$_`" href=`"https://vabeauty.studio$(SvcPath $_ $svc.id)`"/>" }) -join "`n"
  $sAlt += "`n    <xhtml:link rel=`"alternate`" hreflang=`"x-default`" href=`"https://vabeauty.studio$(SvcPath 'es' $svc.id)`"/>"
  foreach ($l in $langs) {
    $urls += "`n  <url>`n    <loc>https://vabeauty.studio$(SvcPath $l $svc.id)</loc>`n    <lastmod>$today</lastmod>`n$sAlt`n  </url>"
  }
}
Write-Text (Join-Path $root 'sitemap.xml') @"
<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">
$urls
</urlset>
"@

Write-Text (Join-Path $root 'robots.txt') @"
User-agent: *
Allow: /

Sitemap: https://vabeauty.studio/sitemap.xml
"@
"built sitemap.xml, robots.txt"
