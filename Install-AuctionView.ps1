<#
.SYNOPSIS
    Cria a view vwauction_getactiveoffers usada pelo sistema de leilao do AIKA.

.DESCRIPTION
    O erro "Table '<database>.vwauction_getactiveoffers' doesn't exist" se
    refere a uma VIEW, nao a tabela auction. Esta view le auction,
    auction_items e characters; portanto essas tres tabelas devem existir
    antes da execucao.

    Por seguranca, uma view ja existente nao e alterada sem -Force. A senha e
    solicitada de forma segura e nunca e gravada no script ou passada na linha
    de comando do mysql.exe.

.EXAMPLE
    .\Install-AuctionView.ps1 -Database aika_db4

.EXAMPLE
    .\Install-AuctionView.ps1 -MySqlHost 192.168.1.50 -Port 3306 `
        -Database aika_db4 -MySqlUser root -Force

.EXAMPLE
    .\Install-AuctionView.ps1 -Database aika_db4 -WhatIf
#>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Database,

    [ValidateNotNullOrEmpty()]
    [string]$MySqlHost = '127.0.0.1',

    [ValidateRange(1, 65535)]
    [int]$Port = 3306,

    [ValidateNotNullOrEmpty()]
    [string]$MySqlUser = 'root',

    [SecureString]$Password,

    [string]$MySqlPath,

    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Resolve-MySqlClient {
    param([string]$RequestedPath)

    if ($RequestedPath) {
        if (-not (Test-Path -LiteralPath $RequestedPath -PathType Leaf)) {
            throw "MySQL client not found: $RequestedPath"
        }
        return (Resolve-Path -LiteralPath $RequestedPath).Path
    }

    $command = Get-Command mysql.exe -ErrorAction SilentlyContinue
    if ($command) {
        return $command.Source
    }

    $candidates = @(@(
        (Join-Path $env:ProgramFiles 'MySQL\MySQL Server 8.0\bin\mysql.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'MySQL\MySQL Server 8.0\bin\mysql.exe')
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) })

    if ($candidates.Count -gt 0) {
        return $candidates[0]
    }

    throw 'mysql.exe was not found. Install MySQL Client or provide -MySqlPath "C:\path\to\mysql.exe".'
}

function Quote-MySqlIdentifier {
    param([Parameter(Mandatory = $true)][string]$Name)

    $backtick = [string][char]96
    return $backtick + $Name.Replace($backtick, $backtick + $backtick) + $backtick
}

$viewName = 'vwauction_getactiveoffers'
$quotedViewName = Quote-MySqlIdentifier $viewName
$createViewSql = @"
CREATE OR REPLACE VIEW $quotedViewName AS
SELECT
    a.AuctionId,
    a.CharacterId,
    c.name AS CharacterName,
    DATE_ADD(a.RegisterDate, INTERVAL a.RegisterTime HOUR) AS ExpireDate,

    a.SellingPrice,

    i.item_id AS ItemId,
    i.app AS ItemLookId,
    i.identific AS IdentificableAddOns,

    i.effect1_index AS EffectId_1,
    i.effect2_index AS EffectId_2,
    i.effect3_index AS EffectId_3,

    i.effect1_value AS EffectValue_1,
    i.effect2_value AS EffectValue_2,
    i.effect3_value AS EffectValue_3,

    i.min AS DurabilityMin,
    i.max AS DurabilityMax,
    i.refine AS Amount_Reinforce,
    i.time AS ItemTime,

    a.ItemType,
    a.ItemLevel,
    a.ReinforceLevel,

    a.Active
FROM auction a
JOIN auction_items i ON i.id = a.auction_itemsId
JOIN characters c ON c.id = a.CharacterId
WHERE a.Active = 1;
"@

$mysqlClient = Resolve-MySqlClient $MySqlPath

if ($WhatIfPreference) {
    Write-Host "WhatIf: would create '$viewName' in database '$Database' on $MySqlHost`:$Port."
    Write-Host 'No connection or database change was made.'
    return
}

if (-not $Password) {
    $Password = Read-Host "MySQL password for $MySqlUser@$MySqlHost" -AsSecureString
}

$plainPassword = [System.Net.NetworkCredential]::new('', $Password).Password
$previousMySqlPassword = [Environment]::GetEnvironmentVariable('MYSQL_PWD', 'Process')
[Environment]::SetEnvironmentVariable('MYSQL_PWD', $plainPassword, 'Process')

try {
    function Invoke-MySqlQuery {
        param([Parameter(Mandatory = $true)][string]$Sql)

        $result = & $mysqlClient "--host=$MySqlHost" "--port=$Port" "--user=$MySqlUser" "--database=$Database" --protocol=TCP --batch --raw --skip-column-names "--execute=$Sql"
        if ($LASTEXITCODE -ne 0) {
            throw "mysql.exe failed while connecting to database '$Database'."
        }
        return @($result)
    }

    $requiredTables = @('auction', 'auction_items', 'characters')
    $availableTables = @(Invoke-MySqlQuery @'
SELECT LOWER(TABLE_NAME)
FROM information_schema.tables
WHERE table_schema = DATABASE()
  AND LOWER(TABLE_NAME) IN ('auction', 'auction_items', 'characters');
'@)
    $missingTables = @($requiredTables | Where-Object { $_ -notin $availableTables })
    if ($missingTables.Count -gt 0) {
        throw "Cannot create '$viewName'. Required table(s) missing in '$Database': $($missingTables -join ', ')."
    }

    $existingType = @(Invoke-MySqlQuery @"
SELECT TABLE_TYPE
FROM information_schema.tables
WHERE table_schema = DATABASE()
  AND table_name = '$viewName';
"@)
    if ($existingType.Count -gt 0 -and $existingType[0] -ne 'VIEW') {
        throw "Cannot create '$viewName': an existing $($existingType[0]) has that name."
    }
    if ($existingType.Count -gt 0 -and -not $Force) {
        Write-Host "View '$viewName' already exists in '$Database'; no change made. Use -Force to replace it."
        return
    }

    $operation = if ($existingType.Count -gt 0) { 'replace' } else { 'create' }
    if ($PSCmdlet.ShouldProcess("$MySqlHost`:$Port/$Database", "$operation view '$viewName'")) {
        Invoke-MySqlQuery $createViewSql | Out-Null
        Invoke-MySqlQuery "SELECT AuctionId, CharacterId, ExpireDate FROM $quotedViewName LIMIT 0;" | Out-Null
        Write-Host "Success: view '$viewName' was $operation`d and validated in '$Database'."
    }
}
finally {
    [Environment]::SetEnvironmentVariable('MYSQL_PWD', $previousMySqlPassword, 'Process')
    $plainPassword = $null
}
