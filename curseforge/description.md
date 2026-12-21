# Free Auction — CurseForge

## Fields

- **Project name:** Free Auction
- **Summary:** Auction house prices in your item tooltips, a warning when you post too low, and a sales and purchase history per character.
- **Main category:** Auction

---

## Description (paste into the Markdown editor)

# Free Auction

Auction house prices in your item tooltips, a warning when you post too low, and a sales and purchase history per character.

## Prices in tooltips

- Press **Scan** while the auction house is open. Nothing scans on its own.
- The lowest price of the last scan appears at the end of item tooltips, with the age of that price.
- Tooltips never send a request to the auction house.
- A scan reads one page at a time, waits for the game's throttle and stops after 60 pages. A scan the game interrupts keeps the prices it already read.

## Low-price warning

- Posting an item below a set share of its lowest scanned price (80 % by default, from 50 to 100 % in Options) prints a warning, with an optional sound.
- The posting is never blocked or changed.

## Sales and purchases

- Sold auctions, bought auctions and won bids are recorded per character: item, quantity, price and time, with totals per day.
- Commodity purchases are priced from the listing when they are confirmed.
- Nothing is bought, sold or changed by the addon.

## Window

- `/fah` opens Free Auction: Scan, Sales, Options and Profiles tabs.
- Free Hub can hold the window and its minimap button.
