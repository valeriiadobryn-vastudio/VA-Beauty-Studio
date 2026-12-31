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
# Extra pages (price list, gift voucher) in all languages, texts in pages.json
$xPages = Read-Text (Join-Path $src 'pages.json') | ConvertFrom-Json
function PPath($l, $id) { $s = $xPages.$id.$l.slug; if ($l -eq 'es') { "/$s/" } else { "/$l/$s/" } }
# Google Analytics + cookie banner: only when config.json has ga_id (e.g. G-XXXXXXX)
$gaId = [string]$config.ga_id
$gaTpl = Read-Text (Join-Path $src 'ga-snippet.html')
function GaSnippet($v) {
  if (-not $gaId) { return '' }
  $txt = [ordered]@{ text=$v['ck_text']; accept=$v['ck_accept']; reject=$v['ck_reject']; more=$v['ck_more']; settings=$v['ck_settings'] } | ConvertTo-Json -Compress
  if ($gaId -like 'GTM-*') { $lib = 'gtm.js'; $start = 'dataLayer.push({ "gtm.start": new Date().getTime(), event: "gtm.js" });' }
  else { $lib = 'gtag/js'; $start = 'gtag("config", "' + $gaId + '");' }
  $gaTpl.Replace('__START__', $start).Replace('__LIB__', $lib).Replace('__GA__', $gaId).Replace('__TXT__', $txt).TrimEnd()
}
# Careers page (self-employed roles) + home banner, texts in careers.json
$xCar = Read-Text (Join-Path $src 'careers.json') | ConvertFrom-Json
function CPath($l) { $s = $xCar.$l.slug; if ($l -eq 'es') { "/$s/" } else { "/$l/$s/" } }
function PLinks($l) { "<a href=`"$(PPath $l 'prices')`">$($xPages.prices.$l.nav)</a> <a href=`"$(PPath $l 'gift')`">$($xPages.gift.$l.nav)</a> <a href=`"$(CPath $l)`">$($xCar.$l.nav)</a>" }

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
  $vars['ga_snippet'] = GaSnippet $vars
  # Price lists as menu rows: name on the left, price on the right ("Name — price")
  foreach ($k in @($vars.Keys | Where-Object { $_ -match '^svc\d+_list$' })) {
    $vars[$k] = [regex]::Replace([string]$vars[$k], '<li>([^<]+?) — ([^<]+)</li>', {
      param($m) $p = $m.Groups[2].Value; $cls = if ($p.Length -gt 8) { 'pr pr-long' } else { 'pr' }
      "<li class=`"$cls`"><span class=`"pr-n`">$($m.Groups[1].Value)</span><span class=`"pr-p`">$p</span></li>" })
  }
  $vars['rating_fmt'] = if ($lang -eq 'en') { [string]$config.google_rating } else { ([string]$config.google_rating).Replace('.', ',') }
  $outDir = if ($isMain) { $root } else { Join-Path $root $lang }
  foreach ($sid in 'manicure', 'pedicure', 'extensions', 'facial') { $vars["sp_link_$sid"] = "$($vars['path'])$($vars["sp_$($sid)_slug"])/" }
  $vars['careers_banner'] = "<aside class=`"hire-banner`" aria-label=`"$($xCar.$lang.nav)`"><p>$($xCar.$lang.banner)</p><a class=`"hire-btn`" href=`"$(CPath $lang)`">$($xCar.$lang.banner_btn) ›</a></aside>"
  $vars['contact_block'] = @"
    <section class="contact-strip contact2" id="contact">
      <div class="c2-inner">
        <div class="c2-brand">
          <img class="c2-logo" src="/img/logo-96.jpg?v=2" width="64" height="64" loading="lazy" alt="">
          <h2 class="c2-name">VA Beauty Studio</h2>
        </div>
        <div class="c2-col">
          <p class="c2-label" aria-hidden="true">📍</p>
          <p>Carrer Albó 2, local 3<br>Ponent, 07013 Palma<br>Illes Balears</p>
          <a class="c2-link" href="https://maps.google.com/?cid=1932279916271104773" target="_blank" rel="noopener">$($vars['map_open']) ›</a>
        </div>
        <div class="c2-col">
          <p class="c2-label" aria-hidden="true">🕙</p>
          <p>$($vars['hours'])</p>
          <p class="c2-phone"><a href="tel:+34684301949">+34 684 301 949</a></p>
        </div>
        <div class="c2-social">
          <a class="c2-ic" href="https://wa.me/34684301949" data-wa target="_blank" rel="noopener" aria-label="WhatsApp"><img src="/img/whatsapp-64.png" width="44" height="44" loading="lazy" alt=""></a>
          <a class="c2-ic" href="https://www.instagram.com/va_beauty_studio__/" target="_blank" rel="noopener" aria-label="Instagram"><img src="/img/instagram.png" width="44" height="44" loading="lazy" alt=""></a>
        </div>
      </div>
    </section>
"@
  $vars['guides_footer'] = (PLinks $lang) + ' ' + $(switch ($lang) { 'es' { '<a href="/guias/">Guías de belleza</a>' } 'en' { '<a href="/en/guides/">Beauty guides</a>' } default { '' } })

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
$langNative = @{ uk='Українська'; es='Español'; en='English'; de='Deutsch'; ru='Русский' }
# One flag link of the language switcher (RU shows letters, no flag)
function LangA($l, $href) { "        <a href=`"$href`" hreflang=`"$l`" lang=`"$l`" data-lang=`"$l`" title=`"$($langNative[$l])`"><span class=`"flag flag-$l`" aria-hidden=`"true`"></span><span class=`"visually-hidden`">$($langNative[$l])</span></a>" }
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
    $v['sp_switcher']    = ($langs | ForEach-Object { LangA $_ (SvcPath $_ $id) }) -join "`n"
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
    # Optional longer text and extra questions (<lang>-svcextra.json)
    $exFaq = @(); if ($v.ContainsKey("sp_$($id)_faq")) { $exFaq = @($v["sp_$($id)_faq"]) }
    $v['sp_extra'] = if ($v.ContainsKey("sp_$($id)_extra")) { "`n`n    <section class=`"guide-body sp-extra`">" + $v["sp_$($id)_extra"] + '</section>' } else { '' }
    $v['sp_faq_extra'] = ($exFaq | ForEach-Object { "`n      <details><summary>$($_[0])</summary><p>$($_[1])</p></details>" }) -join ''
    $v['sp_faq_ld_extra'] = ($exFaq | ForEach-Object { ",`n          { `"@type`": `"Question`", `"name`": `"$($_[0])`", `"acceptedAnswer`": { `"@type`": `"Answer`", `"text`": `"$($_[1])`" } }" }) -join ''
    $v['sp_links'] = (($services | Where-Object { $_.id -ne $id } | ForEach-Object {
      "        <li><a href=`"$(SvcPath $lang $_.id)`">$($v["sp_$($_.id)_h1"])</a></li>" }) +
      "        <li><a href=`"$($v['path'])#services`">$($v['services_heading'])</a></li>" +
      "        <li><a href=`"$(PPath $lang 'prices')`">$($xPages.prices.$lang.nav)</a></li>" +
      "        <li><a href=`"$(PPath $lang 'gift')`">$($xPages.gift.$lang.nav)</a></li>" +
      "        <li><a href=`"$(CPath $lang)`">$($xCar.$lang.nav)</a></li>" + $(if ($lang -eq 'es') { "`n        <li><a href=`"/guias/`">Guías de belleza</a></li>" } elseif ($lang -eq 'en') { "`n        <li><a href=`"/en/guides/`">Beauty guides</a></li>" } else { '' })) -join "`n"
    $out = Join-Path $root ($v['sp_path'].Trim('/') -replace '/', '\')
    Write-Text (Join-Path $out 'index.html') (Fill $svcTpl $v "$lang/$id")
  }
  "built service pages: $id"
}

# Guides (articles), Spanish and English: /guias/<slug>/ and /en/guides/<slug>/
$gLangs = @('es', 'en')
$gText = @{
  es = @{ guides='Guías'; more='Más guías'; h1='Guías de belleza'; read='Leer la guía';
          lead='Respuestas claras sobre uñas, pedicura y cuidado facial, de nuestro salón en Palma.';
          title='Guías de belleza: uñas, pedicura y cuidado facial | VA Beauty Studio';
          desc='Guías de VA Beauty Studio en Palma: pedicura técnica, esmalte semipermanente, Hydrofacial y cuidado masculino. Con precios.' }
  en = @{ guides='Guides'; more='More guides'; h1='Beauty guides'; read='Read the guide';
          lead='Clear answers about nails, pedicures and facial care, from our salon in Palma.';
          title='Beauty guides: nails, pedicure and facial care | VA Beauty Studio';
          desc='Guides by VA Beauty Studio in Palma: machine pedicure, gel polish, Hydrofacial and men''s grooming. With prices.' }
}
function GIndex($l) { if ($l -eq 'es') { '/guias/' } else { '/en/guides/' } }
function GPath($l, $slug) { "$(GIndex $l)$slug/" }
$guides = Get-ChildItem (Join-Path $src 'guides') -Filter *.json | Sort-Object Name | ForEach-Object { @{ id = $_.BaseName; d = (Read-Text $_.FullName | ConvertFrom-Json) } }
$gTpl = Read-Text (Join-Path $src 'guide-template.html')
$gUrls = New-Object System.Collections.Generic.List[object]
function Esc($s) { [Net.WebUtility]::HtmlEncode($s) }
function GSwitch($paths) {
  ($langs | ForEach-Object { $h = if ($paths.ContainsKey($_)) { $paths[$_] } else { $allVars[$_]['path'] }; LangA $_ $h }) -join "`n"
}
function GAlts($paths) {
  $a = ($paths.Keys | Sort-Object | ForEach-Object { "  <link rel=`"alternate`" hreflang=`"$_`" href=`"https://vabeauty.studio$($paths[$_])`" />" }) -join "`n"
  $a + "`n  <link rel=`"alternate`" hreflang=`"x-default`" href=`"https://vabeauty.studio$($paths['es'])`" />"
}
foreach ($g in $guides) {
  $paths = @{}; foreach ($l in $gLangs) { $paths[$l] = GPath $l $g.d.$l.slug }
  $gUrls.Add($paths) | Out-Null
  foreach ($l in $gLangs) {
    $t = $g.d.$l; $v = $allVars[$l].Clone(); $tx = $gText[$l]
    $svcLink = SvcPath $l $g.d.service
    $body = $t.body -replace '\{\{svc_link\}\}', $svcLink -replace '\{\{ext_link\}\}', (SvcPath $l 'extensions') -replace '\{\{link_manicure\}\}', (SvcPath $l 'manicure') -replace '\{\{guide_pedicure\}\}', (GPath $l ($guides | Where-Object { $_.id -eq 'pedicure' }).d.$l.slug)
    $faqHtml = ($t.faq | ForEach-Object { "<details><summary>$(Esc $_[0])</summary><p>$(Esc $_[1])</p></details>" }) -join "`n"
    $ld = [ordered]@{ '@context'='https://schema.org'; '@graph'=@(
      [ordered]@{ '@type'='Article'; headline=$t.h1; description=$t.desc; inLanguage=$l; datePublished=$g.d.date; dateModified=$g.d.date
        image="https://vabeauty.studio/img/$($g.d.img)"; mainEntityOfPage="https://vabeauty.studio$($paths[$l])"
        author=[ordered]@{ '@type'='Organization'; name='VA Beauty Studio'; url='https://vabeauty.studio/' }
        publisher=[ordered]@{ '@id'='https://vabeauty.studio/#salon' } },
      [ordered]@{ '@type'='FAQPage'; mainEntity=@($t.faq | ForEach-Object { [ordered]@{ '@type'='Question'; name=$_[0]; acceptedAnswer=[ordered]@{ '@type'='Answer'; text=$_[1] } } }) },
      [ordered]@{ '@type'='BreadcrumbList'; itemListElement=@(
        [ordered]@{ '@type'='ListItem'; position=1; name=$v['sp_home']; item="https://vabeauty.studio$($v['path'])" },
        [ordered]@{ '@type'='ListItem'; position=2; name=$tx.guides; item="https://vabeauty.studio$(GIndex $l)" },
        [ordered]@{ '@type'='ListItem'; position=3; name=$t.h1; item="https://vabeauty.studio$($paths[$l])" }) }
    ) }
    $others = ($guides | Where-Object { $_.id -ne $g.id } | ForEach-Object { "        <li><a href=`"$(GPath $l $_.d.$l.slug)`">$(Esc $_.d.$l.h1)</a></li>" }) -join "`n"
    $v['g_title'] = Esc $t.title; $v['g_desc'] = Esc $t.desc; $v['g_h1'] = Esc $t.h1; $v['g_lead'] = Esc $t.lead
    $v['g_path'] = $paths[$l]; $v['g_img'] = $g.d.img; $v['g_ogtype'] = 'article'
    $v['g_alternates'] = GAlts $paths; $v['g_switcher'] = GSwitch $paths
    $v['g_ld'] = ($ld | ConvertTo-Json -Depth 8)
    $v['g_index'] = GIndex $l; $v['g_guides'] = $tx.guides; $v['g_crumb'] = " › <span>$(Esc $t.h1)</span>"
    $v['g_main'] = "      <img class=`"guide-img`" src=`"/img/$($g.d.img)`" width=`"700`" height=`"700`" decoding=`"async`" alt=`"$(Esc $t.h1)`">`n      <div class=`"guide-body`">$body</div>`n      <section class=`"faq guide-faq`"><h2 class=`"faq-title`">$($v['faq_title'])</h2>`n$faqHtml`n      </section>"
    $v['g_more'] = "    <section class=`"sp-other`">`n      <h2>$($tx.more)</h2>`n      <ul>`n$others`n      </ul>`n    </section>"
    Write-Text (Join-Path $root (($paths[$l].Trim('/') -replace '/', '\') + '\index.html')) (Fill $gTpl $v "$l/guide/$($g.id)")
  }
  "built guide: $($g.id)"
}
# Guides index page per language
$gIdx = @{}; foreach ($l in $gLangs) { $gIdx[$l] = GIndex $l }
foreach ($l in $gLangs) {
  $v = $allVars[$l].Clone(); $tx = $gText[$l]
  $cards = ($guides | ForEach-Object { $t = $_.d.$l; "        <li class=`"guide-card`"><a href=`"$(GPath $l $t.slug)`"><img src=`"/img/$($_.d.img)`" width=`"700`" height=`"700`" loading=`"lazy`" decoding=`"async`" alt=`"`"><b>$(Esc $t.h1)</b><span>$(Esc $t.lead)</span><em>$($tx.read) ›</em></a></li>" }) -join "`n"
  $ld = [ordered]@{ '@context'='https://schema.org'; '@type'='CollectionPage'; name=$tx.h1; description=$tx.desc; inLanguage=$l; url="https://vabeauty.studio$(GIndex $l)"
    hasPart=@($guides | ForEach-Object { [ordered]@{ '@type'='Article'; headline=$_.d.$l.h1; url="https://vabeauty.studio$(GPath $l $_.d.$l.slug)" } }) }
  $v['g_title'] = Esc $tx.title; $v['g_desc'] = Esc $tx.desc; $v['g_h1'] = Esc $tx.h1; $v['g_lead'] = Esc $tx.lead
  $v['g_path'] = GIndex $l; $v['g_img'] = 'work-unas-rojas.jpg'; $v['g_ogtype'] = 'website'
  $v['g_alternates'] = GAlts $gIdx; $v['g_switcher'] = GSwitch $gIdx
  $v['g_ld'] = ($ld | ConvertTo-Json -Depth 6)
  $v['g_index'] = GIndex $l; $v['g_guides'] = $tx.guides; $v['g_crumb'] = ''
  $v['g_main'] = "      <ul class=`"guide-list`">`n$cards`n      </ul>"
  $v['g_more'] = ''
  Write-Text (Join-Path $root (((GIndex $l).Trim('/') -replace '/', '\') + '\index.html')) (Fill $gTpl $v "$l/guides")
}
$gUrls.Add($gIdx) | Out-Null
"built guides index"

# Price list and gift voucher pages (guide template), all languages
$priceOrder = @('1','2','3','4','10','5','6','7','8')
$priceLink  = @{ '1'='manicure'; '2'='pedicure'; '3'='extensions'; '5'='facial' }
foreach ($xid in 'prices', 'gift') {
  $paths = @{}; foreach ($l in $langs) { $paths[$l] = PPath $l $xid }
  $gUrls.Add($paths) | Out-Null
  $other = if ($xid -eq 'prices') { 'gift' } else { 'prices' }
  foreach ($l in $langs) {
    $t = $xPages.$xid.$l; $v = $allVars[$l].Clone()
    if ($xid -eq 'prices') {
      $main = ($priceOrder | ForEach-Object {
        $lnk = if ($priceLink.ContainsKey($_)) { "<p class=`"price-more`"><a href=`"$(SvcPath $l $priceLink[$_])`">$($v["sp_$($priceLink[$_])_h1"]) ›</a></p>" } else { '' }
        "<section class=`"price-block`"><h2>$($v["svc$($_)_title"]) <span class=`"price-from`">$($v["svc$($_)_price"])</span></h2><ul>$($v["svc$($_)_list"])</ul>$lnk</section>" }) -join "`n"
      $img = 'work-unas-rojas.jpg'
    } else {
      $wa = "https://wa.me/34684301949?text=$([uri]::EscapeDataString($t.wa))"
      $ideas = @("$($v['svc1_title']) — $($v['svc1_price'])", "$($v['svc2_title']) — $($v['svc2_price'])", "$($v['svc3_title']) — $($v['svc3_price'])", $t.combo, $t.any)
      $main = "<h2>$(Esc $t.how)</h2><ol>$(($t.steps | ForEach-Object { "<li>$(Esc $_)</li>" }) -join '')</ol>" +
              "<h2>$(Esc $t.ideas)</h2><ul>$(($ideas | ForEach-Object { "<li>$_</li>" }) -join '')</ul>" +
              "<p class=`"gift-cta`"><a class=`"hero2-btn hero2-btn--wa`" href=`"$wa`" target=`"_blank`" rel=`"noopener`"><img src=`"/img/whatsapp-64.png`" width=`"22`" height=`"22`" alt=`"`" aria-hidden=`"true`"><span>$(Esc $t.button)</span></a></p>"
      $img = 'ai-manicura.jpg'
    }
    $faqHtml = ($t.faq | ForEach-Object { "<details><summary>$(Esc $_[0])</summary><p>$(Esc $_[1])</p></details>" }) -join "`n"
    $url = "https://vabeauty.studio$($paths[$l])"
    $ld = [ordered]@{ '@context'='https://schema.org'; '@graph'=@(
      [ordered]@{ '@type'='WebPage'; name=$t.h1; description=$t.desc; inLanguage=$l; url=$url; about=[ordered]@{ '@id'='https://vabeauty.studio/#salon' } },
      [ordered]@{ '@type'='FAQPage'; mainEntity=@($t.faq | ForEach-Object { [ordered]@{ '@type'='Question'; name=$_[0]; acceptedAnswer=[ordered]@{ '@type'='Answer'; text=$_[1] } } }) },
      [ordered]@{ '@type'='BreadcrumbList'; itemListElement=@(
        [ordered]@{ '@type'='ListItem'; position=1; name=$v['sp_home']; item="https://vabeauty.studio$($v['path'])" },
        [ordered]@{ '@type'='ListItem'; position=2; name=$t.h1; item=$url }) }
    ) }
    $v['g_title'] = Esc $t.title; $v['g_desc'] = Esc $t.desc; $v['g_h1'] = Esc $t.h1; $v['g_lead'] = Esc $t.lead
    $v['g_path'] = $paths[$l]; $v['g_img'] = $img; $v['g_ogtype'] = 'website'
    $v['g_alternates'] = GAlts $paths; $v['g_switcher'] = GSwitch $paths
    $v['g_ld'] = ($ld | ConvertTo-Json -Depth 8)
    $v['g_index'] = $paths[$l]; $v['g_guides'] = Esc $t.h1; $v['g_crumb'] = ''
    $v['g_main'] = "      <div class=`"guide-body xpage-body xpage-$xid`">$main</div>`n      <section class=`"faq guide-faq`"><h2 class=`"faq-title`">$($v['faq_title'])</h2>`n$faqHtml`n      </section>"
    $v['g_more'] = "    <section class=`"sp-other`">`n      <ul>`n        <li><a href=`"$(PPath $l $other)`">$($xPages.$other.$l.nav)</a></li>`n        <li><a href=`"$($v['path'])#services`">$($v['services_heading'])</a></li>`n      </ul>`n    </section>"
    Write-Text (Join-Path $root (($paths[$l].Trim('/') -replace '/', '\') + '\index.html')) (Fill $gTpl $v "$l/$xid")
  }
  "built page: $xid"
}

# Careers page in all languages (JobPosting for Google Jobs)
$cPaths = @{}; foreach ($l in $langs) { $cPaths[$l] = CPath $l }
$gUrls.Add($cPaths) | Out-Null
foreach ($l in $langs) {
  $t = $xCar.$l; $v = $allVars[$l].Clone()
  $waBase = 'https://wa.me/34684301949?text='
  $roles = ($t.roles | ForEach-Object {
    "<li class=`"role-card`"><h3>$(Esc $_[0])</h3><p>$(Esc $_[1])</p><a class=`"role-apply`" href=`"$waBase$([uri]::EscapeDataString($t.wa + $_[0]))`" target=`"_blank`" rel=`"noopener`">$(Esc $t.button) ›</a></li>" }) -join ''
  $main = "<h2>$(Esc $t.roles_h)</h2><ul class=`"role-list`">$roles</ul>" +
          "<h2>$(Esc $t.offer_h)</h2><ul>$(($t.offer | ForEach-Object { "<li>$(Esc $_)</li>" }) -join '')</ul>" +
          "<h2>$(Esc $t.need_h)</h2><ul>$(($t.need | ForEach-Object { "<li>$(Esc $_)</li>" }) -join '')</ul>" +
          "<h2>$(Esc $t.how_h)</h2><ol>$(($t.steps | ForEach-Object { "<li>$(Esc $_)</li>" }) -join '')</ol>" +
          "<p class=`"gift-cta`"><a class=`"hero2-btn hero2-btn--wa`" href=`"$waBase$([uri]::EscapeDataString($t.wa))`" target=`"_blank`" rel=`"noopener`"><img src=`"/img/whatsapp-64.png`" width=`"22`" height=`"22`" alt=`"`" aria-hidden=`"true`"><span>$(Esc $t.button)</span></a></p>"
  $faqHtml = ($t.faq | ForEach-Object { "<details><summary>$(Esc $_[0])</summary><p>$(Esc $_[1])</p></details>" }) -join "`n"
  $url = "https://vabeauty.studio$($cPaths[$l])"
  $jobDesc = "<p>$($t.lead)</p><p>$($t.roles_h):</p><ul>$(($t.roles | ForEach-Object { "<li>$($_[0]) — $($_[1])</li>" }) -join '')</ul><p>$($t.offer_h):</p><ul>$(($t.offer | ForEach-Object { "<li>$_</li>" }) -join '')</ul><p>$($t.need_h):</p><ul>$(($t.need | ForEach-Object { "<li>$_</li>" }) -join '')</ul><p>$($t.how_h): WhatsApp +34 684 301 949.</p>"
  $ld = [ordered]@{ '@context'='https://schema.org'; '@graph'=@(
    [ordered]@{ '@type'='JobPosting'; title=$t.job_title; description=$jobDesc; datePosted=$xCar.posted; validThrough="$($xCar.valid)T23:59"; employmentType=@('CONTRACTOR','PART_TIME','FULL_TIME'); directApply=$false; inLanguage=$l; url=$url
      hiringOrganization=[ordered]@{ '@type'='Organization'; name='VA Beauty Studio'; sameAs='https://vabeauty.studio/'; logo='https://vabeauty.studio/img/logo-512.jpg' }
      jobLocation=[ordered]@{ '@type'='Place'; address=[ordered]@{ '@type'='PostalAddress'; streetAddress='Carrer Albó 2, local 3'; addressLocality='Palma'; addressRegion='Illes Balears'; postalCode='07013'; addressCountry='ES' } } },
    [ordered]@{ '@type'='FAQPage'; mainEntity=@($t.faq | ForEach-Object { [ordered]@{ '@type'='Question'; name=$_[0]; acceptedAnswer=[ordered]@{ '@type'='Answer'; text=$_[1] } } }) },
    [ordered]@{ '@type'='BreadcrumbList'; itemListElement=@(
      [ordered]@{ '@type'='ListItem'; position=1; name=$v['sp_home']; item="https://vabeauty.studio$($v['path'])" },
      [ordered]@{ '@type'='ListItem'; position=2; name=$t.h1; item=$url }) }
  ) }
  $v['g_title'] = Esc $t.title; $v['g_desc'] = Esc $t.desc; $v['g_h1'] = Esc $t.h1; $v['g_lead'] = Esc $t.lead
  $v['g_path'] = $cPaths[$l]; $v['g_img'] = 'ai-manicura.jpg'; $v['g_ogtype'] = 'website'
  $v['g_alternates'] = GAlts $cPaths; $v['g_switcher'] = GSwitch $cPaths
  $v['g_ld'] = ($ld | ConvertTo-Json -Depth 8)
  $v['g_index'] = $cPaths[$l]; $v['g_guides'] = Esc $t.h1; $v['g_crumb'] = ''
  $v['g_main'] = "      <div class=`"guide-body xpage-body xpage-careers`">$main</div>`n      <section class=`"faq guide-faq`"><h2 class=`"faq-title`">$($v['faq_title'])</h2>`n$faqHtml`n      </section>"
  $v['g_more'] = "    <section class=`"sp-other`">`n      <ul>`n        <li><a href=`"$($v['path'])#services`">$($v['services_heading'])</a></li>`n        <li><a href=`"$(PPath $l 'prices')`">$($xPages.prices.$l.nav)</a></li>`n      </ul>`n    </section>"
  Write-Text (Join-Path $root (($cPaths[$l].Trim('/') -replace '/', '\') + '\index.html')) (Fill $gTpl $v "$l/careers")
}
"built page: careers"

# Legal notice + privacy page (Spanish) from config.json owner details
$legalVars = @{ 'legal_date' = (Get-Date -Format 'dd/MM/yyyy') }
foreach ($p in $config.PSObject.Properties) { $legalVars[$p.Name] = $p.Value }
$legalVars['ga_snippet'] = GaSnippet $allVars['es']
$legalVars['legal_cookies_own'] = if ($gaId) { 'Esta web <b>no utiliza cookies de publicidad</b>. Solo usa cookies de análisis de Google Analytics <b>si las aceptas</b> en el aviso de cookies.' } else { 'Esta web <b>no utiliza cookies propias</b> de análisis ni de publicidad.' }
$legalVars['legal_ga'] = if ($gaId) { '<li><b>Google Analytics</b> (Google Ireland Ltd., cargado mediante Google Tag Manager): si pulsas «Aceptar», instala cookies de análisis (_ga, _ga_*, duración máxima 2 años) para contar las visitas de forma agregada. Si pulsas «Rechazar», no se instalan cookies y Google solo recibe señales técnicas sin cookies (modo de consentimiento de Google), sin identificarte. Puedes cambiar tu elección en cualquier momento: <a href="#" data-cookie-settings>Configurar cookies</a>. Base legal: tu consentimiento (art. 22.2 LSSI y art. 6.1.a RGPD).</li>' } else { '' }
Write-Text (Join-Path $root 'legal.html') (Fill (Read-Text (Join-Path $src 'legal-template.html')) $legalVars 'legal')
"built /legal.html"

# 404 page is hand-made: keep its Google tag block (between markers) in sync
$p404 = Join-Path $root '404.html'
$h404 = Read-Text $p404
$ga404 = "<!--ga-->`n" + (GaSnippet $allVars['es']) + "`n  <!--/ga-->"
if ($h404 -match '(?s)<!--ga-->.*?<!--/ga-->') { $h404 = [regex]::Replace($h404, '(?s)<!--ga-->.*?<!--/ga-->', { param($m) $ga404 }) }
else { $h404 = $h404.Replace('</head>', "  $ga404`n</head>") }
Write-Text $p404 $h404
"updated /404.html tag"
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
foreach ($p in $gUrls) {
  $gAlt = ($p.Keys | Sort-Object | ForEach-Object { "    <xhtml:link rel=`"alternate`" hreflang=`"$_`" href=`"https://vabeauty.studio$($p[$_])`"/>" }) -join "`n"
  $gAlt += "`n    <xhtml:link rel=`"alternate`" hreflang=`"x-default`" href=`"https://vabeauty.studio$($p['es'])`"/>"
  foreach ($l in ($p.Keys | Sort-Object)) { $urls += "`n  <url>`n    <loc>https://vabeauty.studio$($p[$l])</loc>`n    <lastmod>$today</lastmod>`n$gAlt`n  </url>" }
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
