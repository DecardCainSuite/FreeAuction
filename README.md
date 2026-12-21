<h1 align="center">Free Auction</h1>
<p align="center">Auction house prices in your tooltips, a warning when you post too low, and a sales history per character.</p>
<p align="center">WoW Forever (1.60.1) · <code>/fah</code></p>

## What it does

- **Prices in tooltips.** Press Scan with the auction house open. The lowest price of the last scan appears at the end of item tooltips, with the age of that price. Nothing is sent to the auction house for a tooltip.
- **Low-price warning.** Post an item below 80 % of its lowest scanned price and a message tells you so. It is a warning only: the posting is never blocked or changed. The threshold is set in Options.
- **Sales history.** Sold auctions are kept per character (item, quantity, price, time), with totals per day.

## Commands

- `/fah` opens the window.
- `/fah scan` starts a scan while the auction house is open.
- `/fah sales` opens the Sales tab.

## Notes

- A scan reads every listing one page at a time and waits for the game's throttle. It stops after 60 pages.
- Purchases and won bids are not recorded yet, only sales.
- Items with a stack above 1 are not checked by the warning: the scan only knows the lowest price of a whole auction.

## Credits

Shared libraries: LibStub, CallbackHandler-1.0, LibDataBroker-1.1, LibDBIcon-1.0 and the LibFree libraries of the suite.
