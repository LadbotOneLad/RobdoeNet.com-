#Requires -Version 5.1
[CmdletBinding()]
param([ValidateSet('All','Guard','Verify')][string]$Mode='All',[string]$AuditDir='C:\RobclawD',[string]$SwarmDir='C:\swarm.bus',[string]$KeyName='RobdoeNet-RoyalGuard-P384',[double]$MinFreeGb=15.0,[switch]$Quiet,[switch]$NoExitCode)
Set-StrictMode -Version Latest; $ErrorActionPreference = 'Stop'
$u8 = [System.Text.UTF8Encoding]::new($false); $guardLog = Join-Path $AuditDir 'ecogeo_lite_guard.jsonl'; $pubPath = Join-Path $AuditDir 'royal_guard.ecdsa384.pub'
function Cnt($x) { if ($null -eq $x) { 0 } elseif ($x -is [string]) { 1 } elseif ($x -is [System.Collections.ICollection]) { $x.Count } else { @($x).Count } }
function H256([byte[]]$b) { $s = [System.Security.Cryptography.SHA256]::Create(); try { ([BitConverter]::ToString($s.ComputeHash($b))).Replace('-','').ToLowerInvariant() } finally { $s.Dispose() } }
function H384([byte[]]$b) { $s = [System.Security.Cryptography.SHA384]::Create(); try { ([BitConverter]::ToString($s.ComputeHash($b))).Replace('-','').ToLowerInvariant() } finally { $s.Dispose() } }
function LastLine([string]$f) { if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { return $null }; $fs = [IO.FileStream]::new($f,'Open','Read','ReadWrite'); try { if ($fs.Length -eq 0) { return $null }; $null = $fs.Seek(-[math]::Min($fs.Length,16384L),'End'); $sr = [IO.StreamReader]::new($fs,$u8); try { $l = @(($sr.ReadToEnd()) -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }); if ((Cnt $l) -gt 0) { $l[-1] } else { $null } } finally { $sr.Dispose() } } finally { $fs.Dispose() } }
function AppendSafe([string]$f,[string]$line) { $d = Split-Path $f -Parent; if ($d -and -not (Test-Path -LiteralPath $d)) { $null = New-Item $d -ItemType Directory -Force }; for ($i=1;$i -le 3;$i++) { try { $fs = [IO.FileStream]::new($f,'Append','Write','Read'); try { $sw = [IO.StreamWriter]::new($fs,$u8); try { $sw.WriteLine($line) } finally { $sw.Dispose() } } finally { $fs.Dispose() }; return $true } catch { Start-Sleep -Milliseconds (30*$i) } }; $false }
function OpenSigner([string]$n) { $pv = [Security.Cryptography.CngProvider]::MicrosoftSoftwareKeyStorageProvider; if (-not [Security.Cryptography.CngKey]::Exists($n,$pv)) { return $null }; $k = [Security.Cryptography.CngKey]::Open($n,$pv); $e = [Security.Cryptography.ECDsaCng]::new($k); $e.HashAlgorithm = [Security.Cryptography.CngAlgorithm]::Sha384; $e }
function RepoPulse([string]$dir) {
    if (-not (Test-Path -LiteralPath (Join-Path $dir '.git') -PathType Container)) { return [ordered]@{present=$false;head='';refs=0;root='0'*64} }
    $hd = ''; $refs = @(); try { $hd = (& git -C $dir rev-parse HEAD 2>$null).Trim(); $refs = @(& git -C $dir for-each-ref --sort=refname --format='%(refname)|%(objectname)' 2>$null) } catch {}
    $rt = if ((Cnt $refs) -gt 0) { H256 $u8.GetBytes("0x01|" + ($refs -join '|')) } else { '0'*64 }
    [ordered]@{present=$true;head=$hd;refs=(Cnt $refs);root=$rt}
}
function Canon($p) {
    $reposOut = [ordered]@{}; foreach ($rk in @('Core-robdoe','ProvMark3-robdoe','Licences','CryptoLibRob')) { $rv = if ($p.shadow.repos -is [Collections.IDictionary]) { $p.shadow.repos[$rk] } else { $p.shadow.repos.PSObject.Properties[$rk].Value }; $reposOut[$rk] = [ordered]@{present=[bool]$rv.present;head=[string]$rv.head;refs=[int]$rv.refs;root=[string]$rv.root} }
    ([ordered]@{utc_timestamp=[string]$p.utc_timestamp;host=[string]$p.host;duration_ms=[long]$p.duration_ms;prev_guard_sha384=[string]$p.prev_guard_sha384;shadow=[ordered]@{receipt_exists=[bool]$p.shadow.receipt_exists;audit_exists=[bool]$p.shadow.audit_exists;hash_match=[bool]$p.shadow.hash_match;audit_sha256=[string]$p.shadow.audit_sha256;rolling_sha256=[string]$p.shadow.rolling_sha256;audit_lines=[int]$p.shadow.audit_lines;chain_breaks=[int]$p.shadow.chain_breaks;drive_free_gb=[double]$p.shadow.drive_free_gb;beam_drift=[string]$p.shadow.beam_drift;repos=$reposOut};ghost=[ordered]@{status=[string]$p.ghost.status;alerts=@($p.ghost.alerts)};chain_mutated=[bool]$p.chain_mutated} | ConvertTo-Json -Depth 6 -Compress)
}
$exitCode = 0; $signer = OpenSigner $KeyName
try {
    if ($Mode -in @('Guard','All')) {
        $sw = [Diagnostics.Stopwatch]::StartNew(); $al = [Collections.Generic.List[string]]::new()
        $rp = Join-Path $AuditDir 'math_audit.receipt.json'; $ap = Join-Path $AuditDir 'math_audit.jsonl'; $sl = Join-Path $AuditDir 'ecogeo_sync.jsonl'
        $re = Test-Path -LiteralPath $rp -PathType Leaf; $ae = Test-Path -LiteralPath $ap -PathType Leaf; $eh = ''; $ah = ''; $hm = $false; $lc = 0; $cb = 0; $rch = '0'*64
        if ($re) { try { $r = Get-Content -LiteralPath $rp -Raw | ConvertFrom-Json; if ($null -ne $r -and (Cnt $r.PSObject.Properties.Match('audit_sha256')) -gt 0) { $eh = ([string]$r.audit_sha256).Trim().ToLowerInvariant() } } catch { $al.Add('CORRUPT_RECEIPT') } }
        if ($ae) {
            $ah = H256 ([IO.File]::ReadAllBytes($ap)); $hm = ($eh -ne '' -and $ah -eq $eh)
            $fs = [IO.FileStream]::new($ap,'Open','Read','ReadWrite'); try { $sr = [IO.StreamReader]::new($fs,$u8); try { while ($null -ne ($ln = $sr.ReadLine())) { if ([string]::IsNullOrWhiteSpace($ln)) { continue }; $lc++; try { $o = ConvertFrom-Json $ln -ErrorAction Stop; if ((Cnt $o.PSObject.Properties.Match('prev_hash')) -gt 0 -and ([string]$o.prev_hash).Trim().ToLowerInvariant() -ne $rch) { $cb++ }; $rch = H256 $u8.GetBytes("$rch`:$ln") } catch { $al.Add("BAD_JSON_L$lc") } } } finally { $sr.Dispose() } } finally { $fs.Dispose() }
        }
        $repos = [ordered]@{}
        foreach ($rn in @('Core-robdoe','ProvMark3-robdoe','Licences','CryptoLibRob')) {
            $rpulse = RepoPulse (Join-Path $AuditDir $rn); $repos[$rn] = $rpulse
            if (-not $rpulse.present) { $al.Add("MISSING_REPO:$rn") }
        }
        $pgl = LastLine $guardLog; $pgh = if ($null -ne $pgl) { H384 $u8.GetBytes($pgl) } else { '0'*96 }
        $dn = (Split-Path $AuditDir -Qualifier).TrimEnd(':'); $dk = Get-PSDrive -Name $dn -ErrorAction SilentlyContinue; $fg = if ($dk -and $null -ne $dk.Free) { [math]::Round(($dk.Free/1GB),2) } else { 0.0 }
        $ld = 'UNKNOWN'; $lsl = LastLine $sl; if ($null -ne $lsl) { try { $so = ConvertFrom-Json $lsl; if ((Cnt $so.PSObject.Properties.Match('xyo_bound_witness')) -gt 0 -and $null -ne $so.xyo_bound_witness -and (Cnt $so.xyo_bound_witness.PSObject.Properties.Match('beam_drift_status')) -gt 0) { $ld = [string]$so.xyo_bound_witness.beam_drift_status } } catch {} }
        if (-not $re) { $al.Add('MISSING_RECEIPT') }; if (-not $ae) { $al.Add('MISSING_AUDIT_JSONL') }; if ($ae -and -not $hm) { $al.Add('SHA256_DRIFT') }; if ($cb -gt 0) { $al.Add("CHAIN_BREAKS:$cb") }; if ($fg -lt $MinFreeGb) { $al.Add("LOW_DISK_${dn}:${fg}GB") }; if ($ld -eq 'ELEVATED_DRIFT') { $al.Add('BEAM_ELEVATED_DRIFT') }
        $gs = if ((Cnt $al) -eq 0) { 'ROYAL_HOLD_OK' } else { 'ESCALATE' }; $sw.Stop()
        $pay = [ordered]@{utc_timestamp=[DateTime]::UtcNow.ToString('o');host=$env:COMPUTERNAME;duration_ms=[long]$sw.ElapsedMilliseconds;prev_guard_sha384=$pgh;shadow=[ordered]@{receipt_exists=$re;audit_exists=$ae;hash_match=$hm;audit_sha256=$ah;rolling_sha256=$rch;audit_lines=$lc;chain_breaks=$cb;drive_free_gb=$fg;beam_drift=$ld;repos=$repos};ghost=[ordered]@{status=$gs;alerts=@($al)};chain_mutated=$false}
        $sb = if ($null -ne $signer) { [Convert]::ToBase64String($signer.SignData($u8.GetBytes((Canon $pay)))) } else { $null }
        $env = [ordered]@{payload=$pay;sig_alg=if($sb){'ECDSA-P384-SHA384'}else{'UNSIGNED'};signature_b64=$sb}
        $jl = $env | ConvertTo-Json -Depth 7 -Compress; $null = AppendSafe $guardLog $jl
        if (Test-Path -LiteralPath $SwarmDir -PathType Container) { $null = AppendSafe (Join-Path $SwarmDir 'ecogeo_lite_guard.jsonl') $jl }
        if ($gs -eq 'ESCALATE') { Write-Warning "[GHOST ESCALATE] $($al -join ', ')"; $exitCode = 1 }
        if (-not $Quiet) { $env | ConvertTo-Json -Depth 7 }
    }
    if ($Mode -in @('Verify','All')) {
        $pm = Get-Content -LiteralPath $pubPath -Raw | ConvertFrom-Json; $ck = [Security.Cryptography.CngKey]::Import([Convert]::FromBase64String($pm.ecc_pub_b64),[Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob); $vf = [Security.Cryptography.ECDsaCng]::new($ck); $vf.HashAlgorithm = [Security.Cryptography.CngAlgorithm]::Sha384
        $eph = '0'*96; $ln = 0; $vc = 0; $fls = [Collections.Generic.List[string]]::new()
        try { $fs = [IO.FileStream]::new($guardLog,'Open','Read','ReadWrite'); try { $sr = [IO.StreamReader]::new($fs,$u8); try { while ($null -ne ($rl = $sr.ReadLine())) { $ln++; if ([string]::IsNullOrWhiteSpace($rl)) { $fls.Add("L$ln`:BLANK"); continue }; try { $eo = ConvertFrom-Json $rl -ErrorAction Stop } catch { $fls.Add("L$ln`:JSON"); continue }; if (([string]$eo.payload.prev_guard_sha384).Trim().ToLowerInvariant() -ne $eph) { $fls.Add("L$ln`:CHAIN_BREAK") }; if ([string]::IsNullOrWhiteSpace([string]$eo.signature_b64)) { $fls.Add("L$ln`:UNSIGNED") } else { $pt = [ordered]@{utc_timestamp=$eo.payload.utc_timestamp;host=$eo.payload.host;duration_ms=$eo.payload.duration_ms;prev_guard_sha384=$eo.payload.prev_guard_sha384;shadow=$eo.payload.shadow;ghost=$eo.payload.ghost;chain_mutated=$eo.payload.chain_mutated}; if (-not $vf.VerifyData($u8.GetBytes((Canon $pt)),[Convert]::FromBase64String([string]$eo.signature_b64))) { $fls.Add("L$ln`:BAD_SIG") } else { $vc++ } }; $eph = H384 $u8.GetBytes($rl) } } finally { $sr.Dispose() } } finally { $fs.Dispose() } } finally { $vf.Dispose(); $ck.Dispose() }
        $sum = [ordered]@{audit_utc=[DateTime]::UtcNow.ToString('o');guard_log=$guardLog;total_frames=$ln;verified_valid=$vc;failure_count=(Cnt $fls);chain_intact=((Cnt $fls) -eq 0 -and $ln -gt 0);head_sha384=$eph;failures=@($fls)}
        if (-not $Quiet) { $sum | ConvertTo-Json -Depth 4 }; if ((Cnt $fls) -gt 0) { $exitCode = 1 }
    }
} finally { if ($null -ne $signer) { $signer.Dispose() } }
Use code with caution.
if (-not $NoExitCode -and $exitCode -ne 0) { exit $exitCode }