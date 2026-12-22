Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
Set-Location "C:\bitcoin-erc721"

@'
$Port   = 9001
$Prefix = "http://127.0.0.1:$Port/"

$Bio = @{
    heart_rate = 62; hrv = 68; stress = 22; sleep_quality = 88; sleep_hours = 7.8; energy = 86; glucose = 96; mental_clarity = 88
}

function Get-EhfSnapshot {
    $Hr = (Get-Date).Hour
    $Circadian = if ($Hr -ge 22 -or $Hr -lt 2) { "deep_sleep" }
                 elseif ($Hr -lt 6)  { "light_sleep" }
                 elseif ($Hr -lt 7)  { "wake_up" }
                 elseif ($Hr -lt 9)  { "morning_peak" }
                 elseif ($Hr -lt 12) { "focus_window" }
                 elseif ($Hr -lt 15) { "post_lunch_dip" }
                 elseif ($Hr -lt 17) { "afternoon_peak" }
                 else                { "evening_wind" }

    $Perf = [Math]::Round((($Bio.hrv + (100 - $Bio.stress) + $Bio.sleep_quality + $Bio.energy) / 4.0), 1)
    $CogState = if ($Circadian -in @("deep_sleep","light_sleep")) { "sleep" }
                elseif ($Perf -ge 85) { "peak_focus" }
                elseif ($Perf -ge 75) { "deep_work" }
                elseif ($Perf -ge 65) { "relaxed" }
                else                  { "recovery" }

    $FreqHz = switch ($CogState) { "peak_focus" { "10.0 Hz (Alpha-Beta)" } "deep_work" { "6.0 Hz (Theta)" } "creative" { "20.0 Hz (Beta-Gamma)" } "recovery" { "2.0 Hz (Delta)" } "sleep" { "1.0 Hz (Delta)" } default { "10.0 Hz (Alpha)" } }
    $Readiness = [Math]::Round((($Perf + 98.0) / 2.0), 1)
    $Level = if ($Readiness -ge 90) { "CRITICAL_READY" } elseif ($Readiness -ge 75) { "READY" } elseif ($Readiness -ge 60) { "CAUTION" } else { "NOT_READY" }

    $Recs = @()
    if ($Bio.heart_rate -gt 100) { $Recs += "Deep breathing breaks (4-7-8 technique)" }
    if ($Bio.stress -gt 60)      { $Recs += "5-min meditation or brief walk" }
    if ($Bio.energy -lt 50)      { $Recs += "Hydrate (500ml water) and take a 10-min walk" }
    if ($Circadian -eq "evening_wind") { $Recs += "Reduce blue light and wind down for sleep" }
    if ($Recs.Count -eq 0)       { $Recs += "Optimal window: stay hydrated and pace focus blocks" }

    return [ordered]@{
        performance_score = $Perf
        circadian_phase   = $Circadian
        cognitive_state   = $CogState
        optimal_frequency = $FreqHz
        tron_alignment    = $Readiness
        readiness_level   = $Level
        biomarkers        = $Bio
        recommendations   = $Recs
    }
}

$Html = @'
<!DOCTYPE html><html><head><meta charset="UTF-8"><title>EHF Biometric HUD (Port 9001)</title>
<style>body{background:#060a10;color:#e2e8f0;font-family:Consolas,monospace;padding:20px}.card{background:#0d1726;border:1px solid #1e3250;padding:15px;margin-bottom:15px;border-radius:6px}.row{display:flex;justify-content:space-between;padding:6px 0;border-bottom:1px dashed #1e3250}input{background:#08101c;color:#00f0ff;border:1px solid #1e3250;padding:4px;width:65px}button{background:#112947;color:#00f0ff;border:1px solid #00f0ff;padding:6px 12px;cursor:pointer}button:hover{background:#00f0ff;color:#000}.ok{color:#00ff88;font-weight:bold}</style>
</head><body>
<h2 style="color:#00f0ff">EHF (EFFICIENT HUMAN FREQUENCY) HUD // PORT 9001</h2>
<div class="card" id="summary">Loading...</div>
<div class="card">
  <h3 style="color:#ffb800;margin-top:0">Update Biomarkers</h3>
  HR: <input id="hr" value="62"> HRV: <input id="hrv" value="68"> Stress: <input id="st" value="22"> Energy: <input id="en" value="86">
  <button onclick="saveBio()">UPDATE</button>
</div>
<div class="card" id="recs">Loading...</div>
<script>
async function saveBio(){
  await fetch('/api/ehf/biomarkers',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({heart_rate:+hr.value,hrv:+hrv.value,stress:+st.value,energy:+en.value})});
  load();
}
async function load(){
  const d=await(await fetch('/api/ehf/status')).json();
  document.getElementById('summary').innerHTML=`
    <div class="row"><span>Performance Score</span><span class="ok">${d.performance_score}%</span></div>
    <div class="row"><span>Circadian Phase</span><span class="ok">${d.circadian_phase.toUpperCase()}</span></div>
    <div class="row"><span>Cognitive State</span><span class="ok">${d.cognitive_state.toUpperCase()} (${d.optimal_frequency})</span></div>
    <div class="row"><span>EHF-TRON Alignment</span><span class="ok">${d.tron_alignment}% [${d.readiness_level}]</span></div>`;
  document.getElementById('recs').innerHTML='<b>Recommendations:</b><br>'+d.recommendations.map(r=>'- '+r).join('<br>');
}
load();setInterval(load,5000);
</script></body></html>
'@

$L = New-Object System.Net.HttpListener
$L.Prefixes.Add($Prefix)
$L.Start()
Write-Host "[LIVE] EHF Dashboard listening on $Prefix" -ForegroundColor Green

while ($L.IsListening) {
    $C = $L.GetContext(); $Req = $C.Request; $Res = $C.Response; $P = $Req.Url.AbsolutePath
    try {
        $Snap = Get-EhfSnapshot
        if ($P -eq "/") {
            $B = [Text.Encoding]::UTF8.GetBytes($Html); $Res.ContentType = "text/html"; $Res.OutputStream.Write($B,0,$B.Length)
        } elseif ($P -in @("/api/ehf/status","/api/ehf/dashboard","/api/ehf/performance","/api/ehf/circadian","/api/ehf/cognitive-state","/api/ehf/alignment")) {
            $B = [Text.Encoding]::UTF8.GetBytes(($Snap | ConvertTo-Json -Depth 4 -Compress)); $Res.ContentType = "application/json"; $Res.OutputStream.Write($B,0,$B.Length)
        } elseif ($P -eq "/api/ehf/recommendations") {
            $B = [Text.Encoding]::UTF8.GetBytes(($Snap.recommendations | ConvertTo-Json -Compress)); $Res.ContentType = "application/json"; $Res.OutputStream.Write($B,0,$B.Length)
        } elseif ($P -eq "/api/ehf/biomarkers") {
            if ($Req.HttpMethod -eq "POST") {
                $In = (New-Object IO.StreamReader($Req.InputStream)).ReadToEnd() | ConvertFrom-Json
                if ($null -ne $In.heart_rate) { $Bio.heart_rate = [int]$In.heart_rate }
                if ($null -ne $In.hrv)        { $Bio.hrv        = [int]$In.hrv }
                if ($null -ne $In.stress)     { $Bio.stress     = [int]$In.stress }
                if ($null -ne $In.energy)     { $Bio.energy     = [int]$In.energy }
            }
            $B = [Text.Encoding]::UTF8.GetBytes(($Bio | ConvertTo-Json -Compress)); $Res.ContentType = "application/json"; $Res.OutputStream.Write($B,0,$B.Length)
        } else { $Res.StatusCode = 404 }
    } finally { $Res.Close() }
}
'@ | Out-File -FilePath ".\Ehf_Engine.ps1" -Encoding utf8 -Force
