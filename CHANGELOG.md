## Free Auction 0.2.0 (unreleased)

- **New look**: every page of the auction house tab is rebuilt in the style of the Free suite, with panels, sortable tables, item icons, quality colors and coins. A line at the bottom always says what is going on.
- **Buy**: shopping lists and recent searches on the left, results on the right with the gap to your last scan. Open an item to see its current offers, set the quantity and buy. Commodities go through the game's confirmation; for equipment the price is read again first, and the purchase is refused if it changed.
- **Search filters**: category, rarity, level, item level, price, exact name and the quantity to buy, behind the Filters button of the Buy page. Shopping lists and recent searches keep the filters. A search now reads all its pages, up to twenty, instead of the first one.
- **Sell**: your bags by category, and the list of what is ready to post. An item shows its current offers, the deposit and what you receive. The price is set one copper under the lowest offer, and matches it when that offer is yours. "Post the list" goes through the items one by one with Post and Skip.
- **My auctions**: your auctions with their position against the last scan, a filter for the undercut ones, and Cancel. A cancelled auction comes back through the game's mailbox.
- **Sales**: what you sold or bought by character over 7, 14 or 30 days, with a chart per day and the list of operations. Also in Free Hub.
- **Scan**: a progress bar, and the value of your bags at the scanned prices.
- **Fixed**: the deposit and the duration of a posting. The addon gave the game a number of hours where it expects the first, second or third duration, so the deposit shown was far too high.
- **Fixed**: stacks in My auctions were compared with the scan at a wrong price.
- **Window**: when the auction house is open, the window is a tab in it. Options, Profiles and Sales stay in the standalone window.
- **New icon**, and the name is written FreeAuction everywhere.
- **Diagnostics**: `/fah diag` prints the state of the auction house calls and the last actions and errors.

## Free Auction 0.1.0 (unreleased)

- **Scan**: one button scans the auction house while it is open. Nothing scans on its own; the scan reads one page at a time, waits for the game's throttle and stops after 60 pages. A scan the game interrupts keeps the prices it already read.
- **Tooltips**: the lowest price of the last scan appears at the end of an item tooltip, with the age of that price ("Scan il y a 2 h").
- **Low-price warning**: posting an item below 80 % of its lowest scanned price (configurable from 50 to 100 %) prints a warning, with an optional sound. The posting is never blocked or changed.
- **Sales**: sold auctions are recorded per character (item, quantity, price, time), with totals per day.
- **Purchases**: bought auctions (buyout paid) and won bids are recorded per character (item, quantity, price, time), with totals per day, next to the sales. Commodity purchases are priced from the listing when they are confirmed. Nothing is bought or changed by the addon.
- **Window**: `/fah` opens it; Scan, Sales, Options and Profiles tabs. Free Hub can hold the window and its minimap button.
