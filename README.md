# Auction view fix scripts

PowerShell script and command notes that create the `vwauction_getactiveoffers`
VIEW required by the Aika Online auction system.

## Files

- `Install-AuctionView.ps1` - creates the view from the `auction`,
  `auction_items` and `characters` tables
- `Commands.txt` - example invocations

## Usage

```powershell
.\Install-AuctionView.ps1 -Database aika_db4
```

The script asks for the MySQL password securely and never stores it.

## Provenance / license

Shared on the RaGEZONE forum by Rafaellor. No license was granted by the
original author; redistributed for reference only. See [NOTICE.md](NOTICE.md).
