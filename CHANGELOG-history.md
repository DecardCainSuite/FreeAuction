# FreeAuction — changelog

Newest first. Each release's notes come from `CHANGELOG.md` at the time it was published.

## FreeAuction 0.2.0

First public release. FreeAuction opens as a tab in the game's auction house window.

- **Buy**: shopping lists and recent searches on the left, results on the right with the gap to your last scan. Open an item to see its current offers, set the quantity and buy. Commodities go through the game's confirmation; for equipment the price is read again first, and the purchase is refused if it changed.
- **Search filters**: category, rarity, level, item level, price, exact name and the quantity to buy. Shopping lists and recent searches keep the filters.
- **Sell**: your bags by category, and the list of what is ready to post. An item shows its current offers, the deposit and what you receive. The price is set one copper under the lowest offer, and matches it when that offer is yours. "Post the list" goes through the items one by one with Post and Skip.
- **My auctions**: your auctions with their position against the last scan, a filter for the undercut ones, and Cancel. A cancelled auction comes back through the game's mailbox.
- **Sales**: what you sold or bought by character over 7, 14 or 30 days, with a chart per day and the list of operations. Also in Free Hub.
- **Scan**: starts on your click only and keeps the prices it read if the game interrupts it. The page also shows the value of your bags at the scanned prices.
- **Tooltips**: the lowest price of the last scan at the end of item tooltips, with its age.
- **Low-price warning**: posting an item below 80 % of its lowest scanned price (50 to 100 % in Options) prints a warning, with an optional sound. The posting is never blocked or changed.
- **Diagnostics**: `/fah diag` prints the state of the auction house calls and the last actions and errors.
