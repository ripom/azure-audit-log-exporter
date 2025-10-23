<#
.SYNOPSIS
    Transforms JSON blobs from an Azure Storage container into a single CSV file.

.DESCRIPTION
    Uses Azure AD authentication (RBAC) to connect to a storage account,
    retrieves JSON blobs from the specified container, flattens them,
    and appends each blob's content into a single CSV file.
    The original JSON files are not stored locally.

.PARAMETER SubscriptionId
    The Azure subscription ID where the storage account resides.

.PARAMETER StorageAccountName
    The name of the Azure Storage Account.

.PARAMETER ContainerName
    The name of the blob container to process.

.PARAMETER OutputCsv
    The path of the CSV file to create. Defaults to ".\FlattenedOutput.csv" in the current directory.

.PARAMETER VerboseOutput
    If specified, enables detailed logging to the console. Otherwise, only the progress bar is shown.

.PARAMETER SinceDate
    (Optional) Only process blobs modified on or after this date (UTC). If not specified, all blobs are processed.

.EXAMPLE
    .\dump-audit-logs.ps1 `
        -SubscriptionId "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx" `
        -StorageAccountName "mystorageaccount" `
        -ContainerName "mycontainer" `
        -OutputCsv "C:\Exports\FlattenedOutput.csv" `
        -SinceDate "2025-10-01" `
        -VerboseOutput
#>

param (
    [Parameter(Mandatory = $true)]
    [string]$SubscriptionId,

    [Parameter(Mandatory = $true)]
    [string]$StorageAccountName,

    [Parameter(Mandatory = $true)]
    [string]$ContainerName,

    [Parameter(Mandatory = $false)]
    [string]$OutputCsv = ".\FlattenedOutput.csv",

    [switch]$VerboseOutput,

    [Parameter(Mandatory = $false)]
    [datetime]$SinceDate
)

# --- Helper: Flatten JSON ---
function Flatten-Json {
    param (
        [Parameter(Mandatory)]
        $InputObject,
        [string]$Prefix = ""
    )

    $flat = @{}

    foreach ($key in $InputObject.Keys) {
        $value = $InputObject[$key]
        $fullKey = if ($Prefix) { "$Prefix.$key" } else { $key }

        if ($key -eq "properties" -and $value -is [string]) {
            try {
                $nested = $value | ConvertFrom-Json -AsHashtable -ErrorAction Stop
                $flat += Flatten-Json -InputObject $nested -Prefix $fullKey
                continue
            } catch {
                $flat[$fullKey] = $value
                continue
            }
        }

        if ($value -is [System.Collections.IDictionary]) {
            $flat += Flatten-Json -InputObject $value -Prefix $fullKey
        } elseif ($value -is [System.Collections.IEnumerable] -and $value -isnot [string]) {
            $flat[$fullKey] = ($value | ConvertTo-Json -Compress)
        } else {
            $flat[$fullKey] = $value
        }
    }

    return $flat
}

# --- Main Execution ---
if ($VerboseOutput) { Write-Host "Setting Azure context to subscription: $SubscriptionId" -ForegroundColor Cyan }
Set-AzContext -SubscriptionId $SubscriptionId | Out-Null

# Ensure output folder exists
$csvFolder = Split-Path -Path $OutputCsv -Parent
if (-not (Test-Path -Path $csvFolder -PathType Container)) {
    if ($VerboseOutput) { Write-Host "Creating output folder: $csvFolder" -ForegroundColor Yellow }
    New-Item -ItemType Directory -Path $csvFolder -Force | Out-Null
}

if ($VerboseOutput) { Write-Host "Creating storage context for account: $StorageAccountName" -ForegroundColor Cyan }
$ctx = New-AzStorageContext -StorageAccountName $StorageAccountName -UseConnectedAccount

if ($VerboseOutput) { Write-Host "Listing blobs in container: $ContainerName" -ForegroundColor Cyan }
$blobs = Get-AzStorageBlob -Container $ContainerName -Context $ctx

# Apply date filter if provided
if ($SinceDate) {
    if ($VerboseOutput) { Write-Host "Filtering blobs modified on or after $SinceDate (UTC)" -ForegroundColor Cyan }
    $blobs = $blobs | Where-Object { $_.LastModified.UtcDateTime -ge $SinceDate.ToUniversalTime() }
}

$totalBlobs = $blobs.Count
$processed = 0
$startTime = Get-Date
$headerWritten = Test-Path $OutputCsv
$columnSet = @()

# Global batch across multiple blobs
$globalBatch = @()
$blobBatchSize = 100
$blobCounter = 0

foreach ($blob in $blobs) {
    $processed++
    $blobCounter++
    $blobName = $blob.Name

    # ETA calculation
    $elapsed = (Get-Date) - $startTime
    $avgTime = $elapsed.TotalSeconds / $processed
    $remaining = $totalBlobs - $processed
    $etaSeconds = [math]::Round($avgTime * $remaining)
    $eta = [TimeSpan]::FromSeconds($etaSeconds)

    Write-Progress -Activity "Processing blobs..." `
                   -Status "Processed $processed of $totalBlobs — ETA: $($eta.ToString())" `
                   -PercentComplete (($processed / $totalBlobs) * 100)

    $tempFile = [System.IO.Path]::GetTempFileName()
    Get-AzStorageBlobContent -Blob $blobName -Container $ContainerName -Context $ctx -Destination $tempFile -Force | Out-Null

    try {
        $raw = Get-Content $tempFile -Raw
        Remove-Item $tempFile -Force
        $segments = $raw -split "`r?`n(?=\{)"

        foreach ($segment in $segments) {
            try {
                $json = $segment | ConvertFrom-Json -AsHashtable -ErrorAction Stop
                $flatRow = Flatten-Json -InputObject $json

                # Freeze schema on first row
                if (-not $columnSet -or $columnSet.Count -eq 0) {
                    $columnSet = $flatRow.Keys
                }

                # Build object with full schema, fill missing with $null
                $obj = [pscustomobject]@{}
                foreach ($col in $columnSet) {
                    $value = $null
                    if ($flatRow.ContainsKey($col)) { $value = $flatRow[$col] }
                    if ($value -is [System.Collections.IEnumerable] -and $value -isnot [string]) {
                        $value = ($value | ConvertTo-Json -Compress)
                    }
                    $obj | Add-Member -NotePropertyName $col -NotePropertyValue $value
                }

                $globalBatch += $obj
            } catch {
                if ($VerboseOutput) { Write-Warning "Failed to parse JSON segment in blob ${blobName}: $($_.Exception.Message)" }
            }
        }

        # Flush every 100 blobs
        if ($blobCounter -ge $blobBatchSize) {
            if ($globalBatch.Count -gt 0) {
                if (-not $headerWritten) {
                    $globalBatch | Export-Csv -Path $OutputCsv -NoTypeInformation -Force
                    $headerWritten = $true
                } else {
                    $globalBatch | Export-Csv -Path $OutputCsv -NoTypeInformation -Append
                }
                $globalBatch = @()
            }
            $blobCounter = 0
        }

    } catch {
        if ($VerboseOutput) { Write-Warning "Failed to process blob ${blobName}: $($_.Exception.Message)" }
    }
}

# Flush any remaining rows
if ($globalBatch.Count -gt 0) {
    if (-not $headerWritten) {
        $globalBatch | Export-Csv -Path $OutputCsv -NoTypeInformation -Force
    } else {
        $globalBatch | Export-Csv -Path $OutputCsv -NoTypeInformation -force -Append
    }
}

Write-Progress -Activity "Processing blobs..." -Completed
if ($VerboseOutput) { Write-Host "All blobs processed. Combined CSV saved to: $OutputCsv" -ForegroundColor Magenta }
