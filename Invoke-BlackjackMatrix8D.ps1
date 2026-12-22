Set-StrictMode -Version Latest

function New-8DeckShoeMatrix {
    $Suits  = @("Spades", "Hearts", "Diamonds", "Clubs")
    $Ranks  = @("2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A")
    $Values = @{ "2"=2; "3"=3; "4"=4; "5"=5; "6"=6; "7"=7; "8"=8; "9"=9; "10"=10; "J"=10; "Q"=10; "K"=10; "A"=11 }
    $InvTag = @{ "2"=-1; "3"=-1; "4"=-1; "5"=-1; "6"=-1; "7"=0; "8"=0; "9"=0; "10"=1; "J"=1; "Q"=1; "K"=1; "A"=1 }

    $Shoe = New-Object System.Collections.Generic.List[object]
    for ($d = 1; $d -le 8; $d++) {
        for ($s = 0; $s -lt 4; $s++) {
            for ($r = 0; $r -lt 13; $r++) {
                $rk = $Ranks[$r]
                $Shoe.Add([pscustomobject]@{
                    Deck       = $d
                    Suit       = $Suits[$s]
                    Rank       = $rk
                    Value      = $Values[$rk]
                    Polarity   = $InvTag[$rk]
                    MatrixCell = "D${d}:S$($s+1):R$($r+1)"
                })
            }
        }
    }
    return $Shoe
}

function Get-MatrixOptimalAction {
    param(
        [int]$PlayerTotal,
        [int]$DealerUp,
        [bool]$IsSoft,
        [bool]$IsPair,
        [int]$PairRankVal,
        [double]$TrueCount
    )

    if ($IsPair) {
        if ($PairRankVal -eq 11 -or $PairRankVal -eq 8) { return "SPLIT (Always)" }
        if ($PairRankVal -eq 10) {
            if ($TrueCount -le -4 -and $DealerUp -eq 6) { return "SPLIT (Inverted Deviation TC<=-4)" }
            if ($TrueCount -le -5 -and $DealerUp -eq 5) { return "SPLIT (Inverted Deviation TC<=-5)" }
            return "STAND (20)"
        }
        if ($PairRankVal -eq 9) {
            if ($DealerUp -in @(7, 10, 11)) { return "STAND (18)" }
            return "SPLIT"
        }
        if ($PairRankVal -eq 7) { return $(if ($DealerUp -le 7) { "SPLIT" } else { "HIT" }) }
        if ($PairRankVal -eq 6) { return $(if ($DealerUp -le 6) { "SPLIT" } else { "HIT" }) }
        if ($PairRankVal -eq 4) { return $(if ($DealerUp -in @(5, 6)) { "SPLIT" } else { "HIT" }) }
        if ($PairRankVal -in @(2, 3)) { return $(if ($DealerUp -le 7) { "SPLIT" } else { "HIT" }) }
    }

    if ($IsSoft) {
        if ($PlayerTotal -ge 20) { return "STAND" }
        if ($PlayerTotal -eq 19) { return $(if ($DealerUp -eq 6) { "DOUBLE (else STAND)" } else { "STAND" }) }
        if ($PlayerTotal -eq 18) {
            if ($DealerUp -in @(2, 3, 4, 5, 6)) { return "DOUBLE (else STAND)" }
            if ($DealerUp -in @(9, 10, 11)) { return "HIT" }
            return "STAND"
        }
        if ($PlayerTotal -eq 17) { return $(if ($DealerUp -in @(3, 4, 5, 6)) { "DOUBLE (else HIT)" } else { "HIT" }) }
        if ($PlayerTotal -in @(15, 16)) { return $(if ($DealerUp -in @(4, 5, 6)) { "DOUBLE (else HIT)" } else { "HIT" }) }
        if ($PlayerTotal -in @(13, 14)) { return $(if ($DealerUp -in @(5, 6)) { "DOUBLE (else HIT)" } else { "HIT" }) }
    }

    if ($PlayerTotal -ge 17) { return "STAND" }
    if ($PlayerTotal -eq 16) {
        if ($DealerUp -eq 10 -and $TrueCount -le 0) { return "STAND (Inverted Deviation TC<=0)" }
        if ($DealerUp -eq 9 -and $TrueCount -le -5) { return "STAND (Inverted Deviation TC<=-5)" }
        if ($DealerUp -in @(9, 10, 11)) { return "SURRENDER (else HIT)" }
        return $(if ($DealerUp -le 6) { "STAND" } else { "HIT" })
    }
    if ($PlayerTotal -eq 15) {
        if ($DealerUp -eq 10 -and $TrueCount -le -4) { return "STAND (Inverted Deviation TC<=-4)" }
        if ($DealerUp -eq 10) { return "SURRENDER (else HIT)" }
        return $(if ($DealerUp -le 6) { "STAND" } else { "HIT" })
    }
    if ($PlayerTotal -in @(13, 14)) {
        if ($PlayerTotal -eq 13 -and $DealerUp -eq 2 -and $TrueCount -ge 1) { return "HIT (Inverted Deviation TC>=1)" }
        return $(if ($DealerUp -le 6) { "STAND" } else { "HIT" })
    }
    if ($PlayerTotal -eq 12) {
        if ($DealerUp -eq 3 -and $TrueCount -le -2) { return "STAND (Inverted Deviation TC<=-2)" }
        if ($DealerUp -eq 2 -and $TrueCount -le -3) { return "STAND (Inverted Deviation TC<=-3)" }
        if ($DealerUp -eq 4 -and $TrueCount -gt 0) { return "HIT (Inverted Deviation TC>0)" }
        return $(if ($DealerUp -in @(4, 5, 6)) { "STAND" } else { "HIT" })
    }
    if ($PlayerTotal -eq 11) { return "DOUBLE (else HIT)" }
    if ($PlayerTotal -eq 10) {
        if ($DealerUp -in @(10, 11) -and $TrueCount -le -4) { return "DOUBLE (Inverted Deviation TC<=-4)" }
        return $(if ($DealerUp -le 9) { "DOUBLE (else HIT)" } else { "HIT" })
    }
    if ($PlayerTotal -eq 9) {
        if ($DealerUp -eq 2 -and $TrueCount -le -1) { return "DOUBLE (Inverted Deviation TC<=-1)" }
        if ($DealerUp -eq 7 -and $TrueCount -le -3) { return "DOUBLE (Inverted Deviation TC<=-3)" }
        return $(if ($DealerUp -in @(3, 4, 5, 6)) { "DOUBLE (else HIT)" } else { "HIT" })
    }
    return "HIT"
}

function Invoke-BlackjackMatrix8D {
    param(
        [int]$PlayerTotal  = 16,
        [int]$DealerUp     = 10,
        [switch]$Soft,
        [switch]$Pair,
        [int]$PairRankVal  = 8,
        [int]$CardsDealt   = 104,
        [int]$RunningCount = -4
    )

    $Shoe = New-8DeckShoeMatrix
    $TotalCards = $Shoe.Count
    $RemainingCards = [Math]::Max(1, $TotalCards - $CardsDealt)
    $DecksRemaining = [Math]::Round($RemainingCards / 52.0, 2)
    $TrueCount = [Math]::Round($RunningCount / [Math]::Max(0.5, $DecksRemaining), 2)

    $Action = Get-MatrixOptimalAction `
        -PlayerTotal $PlayerTotal -DealerUp $DealerUp `
        -IsSoft $Soft.IsPresent -IsPair $Pair.IsPresent `
        -PairRankVal $PairRankVal -TrueCount $TrueCount

    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host " 8-DECK MATRIX ENGINE (52 x 8 = $TotalCards CARDS) // INVERTED POLARITY" -ForegroundColor Yellow
    Write-Host "========================================================================" -ForegroundColor Cyan
    Write-Host " Polarity Map   : [2-6 = -1] | [7-9 = 0] | [10-A = +1]" -ForegroundColor Magenta
    Write-Host (" Cards Dealt    : {0} / {1} | Remaining Decks: {2:F2}" -f $CardsDealt, $TotalCards, $DecksRemaining) -ForegroundColor Gray
    Write-Host (" Running Count  : {0:+#;-#;0} | True Count: {1:+#0.00;-#0.00;0.00}" -f $RunningCount, $TrueCount) -ForegroundColor Cyan
    Write-Host (" Hand State     : Player={0} (Soft={1}, Pair={2}) vs Dealer Up={3}" -f $PlayerTotal, $Soft.IsPresent, $Pair.IsPresent, $DealerUp) -ForegroundColor White
    Write-Host "------------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host (" OPTIMAL PLAY   : {0}" -f $Action) -ForegroundColor Green
    Write-Host "========================================================================" -ForegroundColor Cyan
}

