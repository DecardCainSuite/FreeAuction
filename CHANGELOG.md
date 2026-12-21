## Free Auction 0.2.0 (unreleased)

- **Shopping**: shopping lists and a search of the auction house (filtered, one search at a time). Commodities can be bought from the list after the game's confirmation.
- **Posting**: the bags list shows what can be sold. The price is prefilled one copper under the lowest scanned price, with quantity and duration (2, 8 or 24 hours). The deposit is shown before posting, and Skip and Post go through the list one item at a time.
- **My auctions**: reads your current auctions, shows which are undercut, and cancels them. Cancelled items come back through the mailbox, and a Take button brings them into the bags.
- **Equipment**: the Buy page lists the single auctions of an item (Listings). Pick one, then confirm: the price is read again before buying, and the purchase is refused if the auction changed or is yours.
- **Window**: when the auction house is open, the window is a tab in it. Options and Profiles stay in the standalone window.
- **Sales**: a character filter and a chart of sales per day for the last 14 days.
- **Diagnostics**: `/fah diag` prints the state of the auction house calls and the last actions and errors.

## Free Auction 0.1.0 (unreleased)

- **Scan**: one button scans the auction house while it is open. Nothing scans on its own; the scan reads one page at a time, waits for the game's throttle and stops after 60 pages. A scan the game interrupts keeps the prices it already read.
- **Tooltips**: the lowest price of the last scan appears at the end of an item tooltip, with the age of that price ("Scan il y a 2 h").
- **Low-price warning**: posting an item below 80 % of its lowest scanned price (configurable from 50 to 100 %) prints a warning, with an optional sound. The posting is never blocked or changed.
- **Sales**: sold auctions are recorded per character (item, quantity, price, time), with totals per day.
- **Purchases**: bought auctions (buyout paid) and won bids are recorded per character (item, quantity, price, time), with totals per day, next to the sales. Commodity purchases are priced from the listing when they are confirmed. Nothing is bought or changed by the addon.
- **Window**: `/fah` opens it; Scan, Sales, Options and Profiles tabs. Free Hub can hold the window and its minimap button.
