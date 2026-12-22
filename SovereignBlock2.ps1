# ==============================================================================
# BLOCK 2: 8 GB PIEQUARTZ DIAMOND ROTATION ENGINE (UNMANAGED RAM RING)
# ==============================================================================

$DiamondCSharp = @"
using System;
using System.Runtime.InteropServices;
using System.Security.Cryptography;

public class PieQuartzDiamond : IDisposable {
    // 4 Diamond Vertices x 2 GB each = 8 GB Total Pinned Allocation
    private const long VertexBytes = 2147483648L; // 2 GB (2 * 1024^3)
    private IntPtr[] _vertices = new IntPtr[4];
    private string[] _vertexNames = new string[] { "NORTH (0.034)", "EAST (0.052)", "SOUTH (0.750)", "WEST (0.150)" };
    private double[] _seeds = new double[] { 0.034, 0.052, 0.75, 0.15 };
    private int _phaseIndex = 0;
    private bool _allocated = false;

    public void AllocateRing() {
        if (_allocated) return;
        for (int i = 0; i < 4; i++) {
            _vertices[i] = Marshal.AllocHGlobal(new IntPtr(VertexBytes));
            // Touch memory pages & stamp seed header at offset 0
            byte[] seedBytes = BitConverter.GetBytes(_seeds[i]);
            Marshal.Copy(seedBytes, 0, _vertices[i], seedBytes.Length);
        }
        _allocated = true;
    }

    public string RotateStep(byte[] payload) {
        if (!_allocated) throw new InvalidOperationException("Diamond ring not allocated.");

        int activeVertex = _phaseIndex % 4;
        IntPtr targetPtr = _vertices[activeVertex];

        // Write payload right after the 8-byte seed header
        int writeLen = Math.Min(payload.Length, (int)(VertexBytes - 16));
        Marshal.WriteInt32(targetPtr, 8, writeLen);
        Marshal.Copy(payload, 0, IntPtr.Add(targetPtr, 16), writeLen);

        // Compute SHA-256 over seed + payload block
        byte[] verifyBuffer = new byte[16 + writeLen];
        Marshal.Copy(targetPtr, verifyBuffer, 0, verifyBuffer.Length);

        string seal;
        using (var sha = SHA256.Create()) {
            seal = BitConverter.ToString(sha.ComputeHash(verifyBuffer)).Replace("-", "").ToLowerInvariant();
        }

        string status = string.Format("Phase {0} | Vertex [{1}] -> {2} | Bytes: {3} | Seal: {4}",
            _phaseIndex, activeVertex, _vertexNames[activeVertex], writeLen, seal.Substring(0, 16));

        _phaseIndex++;
        return status;
    }

    public int GetCurrentPhase() {
        return _phaseIndex;
    }

    public void Dispose() {
        if (!_allocated) return;
        for (int i = 0; i < 4; i++) {
            if (_vertices[i] != IntPtr.Zero) {
                Marshal.FreeHGlobal(_vertices[i]);
                _vertices[i] = IntPtr.Zero;
            }
        }
        _allocated = false;
    }
}
"@

if (-not ([System.Management.Automation.PSTypeName]'PieQuartzDiamond').Type) {
    Add-Type -TypeDefinition $DiamondCSharp -Language CSharp
}

# Initialize Global 8 GB Diamond Instance
if ($null -eq $Global:DiamondRing) {
    $Global:DiamondRing = New-Object PieQuartzDiamond
    $Global:DiamondRing.AllocateRing()
}

# Helper Wrapper: Rotate a String/JSON State Through the Next Diamond Vertex
function Step-DiamondRotation {
    param(
        [Parameter(Mandatory=$true)][string]$Payload
    )
    $Bytes = [System.Text.Encoding]::UTF8.GetBytes($Payload)
    $Result = $Global:DiamondRing.RotateStep($Bytes)
    Write-Host "[DIAMOND] $Result" -ForegroundColor Magenta
    return $Result
}

# Clean Release Function (When Shutting Down)
function Dismount-DiamondRing {
    if ($null -ne $Global:DiamondRing) {
        $Global:DiamondRing.Dispose()
        $Global:DiamondRing = $null
        [System.GC]::Collect()
        Write-Host "[DIAMOND] 8 GB Unmanaged Ring Released." -ForegroundColor Yellow
    }
}

Write-Host "[READY] Block 2 PieQuartz Diamond Active | 8.00 GB Allocated (4 x 2 GB Vertices) | Seeds: 0.034, 0.052, 0.75, 0.15" -ForegroundColor Cyan
