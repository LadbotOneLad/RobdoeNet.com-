param(
  [string[]]$RpcUrls = @('http://127.0.0.1:31334','http://127.0.0.1:31337'),
  [string]$LedgerPath = 'C:\RobdoeNet.com\chon_ascii_oracle\chon_dag_ledger.jsonl'
)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
foreach ($u in $RpcUrls) {
  $line = & python (Join-Path $here 'loom_weft.py') $u $LedgerPath
  $obj  = $line | ConvertFrom-Json
  if (Get-Command rustc -ErrorAction SilentlyContinue) {
    $exe = Join-Path $here 'loom_verify.exe'
    if (-not (Test-Path -LiteralPath $exe)) { & rustc (Join-Path $here 'loom_verify.rs') -O -o $exe }
    if (Test-Path -LiteralPath $exe) { & $exe $LedgerPath $obj.rootSha256 }
  }
  $obj
}
