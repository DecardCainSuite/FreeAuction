## Free Auction 0.1.0 (unreleased)

- **Scan**: one button scans the auction house while it is open. Nothing scans on its own; the scan reads one page at a time, waits for the game's throttle and stops after 60 pages. A scan the game interrupts keeps the prices it already read.
- **Tooltips**: the lowest price of the last scan appears at the end of an item tooltip, with the age of that price ("Scan il y a 2 h").
- **Low-price warning**: posting an item below 80 % of its lowest scanned price (configurable from 50 to 100 %) prints a warning, with an optional sound. The posting is never blocked or changed.
- **Sales**: sold auctions are recorded per character (item, quantity, price, time), with totals per day.
- **Purchases**: bought auctions (buyout paid) and won bids are recorded per character (item, quantity, price, time), with totals per day, next to the sales. Commodity purchases are priced from the listing when they are confirmed. Nothing is bought or changed by the addon.
- **Window**: `/fah` opens it; Scan, Sales, Options and Profiles tabs. Free Hub can hold the window and its minimap button.
