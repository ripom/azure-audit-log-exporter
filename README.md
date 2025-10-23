# 📊 Azure Audit Log Flattener

A PowerShell script that transforms JSON audit logs from Azure Storage into a unified, analysis-ready CSV file using Azure AD authentication.

## 🎯 Overview

This tool connects to Azure Storage via RBAC (no storage keys required), retrieves JSON blobs, flattens nested structures, and streams the results into a single CSV file. Perfect for processing Azure audit logs, activity logs, or any JSON-formatted blob storage data.

### Key Capabilities

- 🔐 **Secure Authentication** – Uses Azure AD/RBAC (no storage account keys)
- 📦 **Batch Processing** – Efficiently processes large blob containers
- 🔄 **Smart Flattening** – Handles deeply nested JSON, including embedded `properties` fields
- 📅 **Date Filtering** – Process only blobs modified after a specific date
- 📊 **Single CSV Output** – Consolidates all data with consistent schema
- ⚡ **Progress Tracking** – Real-time progress bar with ETA
- 🛡️ **Append-Safe** – Appends to existing files without duplicating headers
- 🔍 **Optional Verbose Logging** – Detailed diagnostics when needed

---

## 📋 Prerequisites

- **PowerShell 7.0+** (recommended for best performance)
- **Azure PowerShell Module** (`Az`)
- **Azure RBAC permissions** on the target storage account:
  - `Storage Blob Data Reader` or higher

### Install Azure PowerShell Module

```powershell
Install-Module Az -Scope CurrentUser -Force
```

---

## 🚀 Usage

### Basic Example

```powershell
.\dump-audit-logs.ps1 `
    -SubscriptionId "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx" `
    -StorageAccountName "mystorageaccount" `
    -ContainerName "audit-logs"
```

### Advanced Example with Date Filter

```powershell
.\dump-audit-logs.ps1 `
    -SubscriptionId "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx" `
    -StorageAccountName "mystorageaccount" `
    -ContainerName "audit-logs" `
    -OutputCsv "C:\Exports\AuditLogs_2025.csv" `
    -SinceDate "2025-10-01" `
    -VerboseOutput
```

---

## ⚙️ Parameters

| Parameter | Required | Type | Default | Description |
|-----------|----------|------|---------|-------------|
| `SubscriptionId` | ✅ | String | - | Azure subscription ID containing the storage account |
| `StorageAccountName` | ✅ | String | - | Name of the Azure Storage Account |
| `ContainerName` | ✅ | String | - | Blob container to process |
| `OutputCsv` | ❌ | String | `.\FlattenedOutput.csv` | Output CSV file path |
| `SinceDate` | ❌ | DateTime | - | Only process blobs modified on or after this date (UTC) |
| `VerboseOutput` | ❌ | Switch | `$false` | Enable detailed console logging |

---

## 📤 Output

The script generates a **single CSV file** with:

- ✅ Flattened JSON structure (nested objects become dot-notated columns)
- ✅ Consistent schema across all rows (missing fields filled with nulls)
- ✅ Arrays and complex objects serialized as JSON strings
- ✅ Header written only once (safe for append operations)

### Example Output Structure

```csv
time,operationName,category,properties.result,properties.userId,...
2025-10-23T10:00:00Z,Write,AuditLogs,Success,user@domain.com,...
2025-10-23T10:05:00Z,Delete,AuditLogs,Success,admin@domain.com,...
```

---

## 🔧 How It Works

1. **Authenticate** – Connects to Azure using your current session credentials
2. **List Blobs** – Retrieves all blobs from the specified container (optionally filtered by date)
3. **Download & Parse** – Streams each blob, splits multi-line JSON, and parses segments
4. **Flatten** – Recursively flattens nested JSON objects (including stringified `properties` fields)
5. **Schema Freeze** – Establishes column structure from first row, applies to all subsequent rows
6. **Batch Write** – Writes to CSV in batches (every 100 blobs) for memory efficiency
7. **Progress** – Displays real-time progress with ETA

---

## 💡 Best Practices

### Performance
- Use `-SinceDate` to limit processing to recent data
- Run from a VM in the same Azure region to reduce latency
- Process large containers during off-peak hours

### Reliability
- Enable `-VerboseOutput` during initial testing
- Monitor for parsing errors in verbose logs
- Verify CSV schema before large-scale analysis

### Automation
- Schedule via **Azure Automation Runbooks** or **Task Scheduler**
- Store output in a dedicated folder structure (e.g., `\Exports\YYYY-MM-DD\`)
- Chain with data processing tools (Power BI, Azure Data Factory, pandas)

### Security
- Ensure RBAC permissions are properly scoped
- Use managed identities when running in Azure services
- Avoid storing credentials in scripts or environment variables

---

## 🐛 Troubleshooting

| Issue | Solution |
|-------|----------|
| **"Subscription not found"** | Verify `SubscriptionId` and your Azure login (`Connect-AzAccount`) |
| **"Storage account not accessible"** | Confirm RBAC role (`Storage Blob Data Reader`) is assigned |
| **Empty CSV output** | Check container has blobs and date filter isn't excluding all data |
| **Parsing errors** | Run with `-VerboseOutput` to identify malformed JSON |
| **Memory issues** | Reduce batch size in script or process smaller date ranges |

---

## 📚 Additional Resources

- [Azure Storage RBAC Roles](https://learn.microsoft.com/azure/storage/blobs/authorize-access-azure-active-directory)
- [PowerShell 7 Installation](https://learn.microsoft.com/powershell/scripting/install/installing-powershell)
- [Az PowerShell Module Docs](https://learn.microsoft.com/powershell/azure/)

---

## 📝 Notes

- **Cross-Platform**: Works on Windows, Linux, and macOS with PowerShell 7+
- **Idempotent**: Safe to re-run against the same container (appends only new data when using date filters)
- **Memory Efficient**: Streams blobs and writes in batches to handle large datasets
- **Schema Consistency**: Freezes column structure from first valid row to ensure uniform output

---

## 📄 License

This script is provided as-is for Azure administrative and audit log processing purposes.

---

**Version**: 2.0  
**Last Updated**: 2025-10-23  
**Author**: Azure Operations Team