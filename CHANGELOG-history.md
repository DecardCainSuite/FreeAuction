# FreeAuction — changelog

Newest first. Each release's notes come from `CHANGELOG.md` at the time it was published.

## FreeAuction 0.6.0

- **One icon per addon**: the tabs that addons add under the auction house (Auctionator, TradeSkillMaster and others) no longer leave the window. Each addon has one icon, and its tabs open when you click it. It works with every addon that uses the shared library LibAHTab. You can turn it off in the options.

## FreeAuction 0.5.1

- **New icon**: the whole Free suite has new icons, one object per addon in the same colours, easier to tell apart in the AddOns list and in Free Hub.

## FreeAuction 0.5.0

- **Selling defaults**: choose once how you sell, in the new "Selling" page of the options: quantity per auction (Max, 1, 5, 10, 20 or your own number), duration (2, 8 or 24 h) and price (one copper under the lowest offer, or the same price). Every item you choose to sell opens with them, in "Post the list" too.
- **Selling in lots**: with a fixed quantity, the item stays on screen until its last units are posted, one click on Post for each auction. This can be turned off.
- **Posting in a row is fast**: after a sale is confirmed, Post is ready for the next one at once. FreeAuction no longer reads your auctions after each sale, reads the price of a material in one request instead of two, and the button no longer blinks between two sales.
- You can still change everything before posting: what you change for an item wins until it is posted.
- The "Defaults" button of the Sell page and `/fah options` open these settings.

## FreeAuction 0.4.0

- **New list from Wowhead**: copy the reagents of a craft on its Wowhead page, paste them in the window, and get a shopping list with the exact names and the quantities. The window shows what to select, then what it understood before anything is created. A line it cannot read is shown, never dropped in silence.

## FreeAuction 0.3.3

- **Shopping lists, how many to buy**: a "Qty" field next to the search. The quantity is kept with the item in your list, shown next to its name (x20), and filled in when you open the item. The pen changes it.
- When fewer are for sale than you want, all of them are taken and the window says so.
- Adding an item already in the list with another quantity changes its quantity. Your lists stay as they are.
- "Quantity" is no longer among the filters: it has its own field.

## FreeAuction 0.3.2

- **Sell page, "You receive"**: the auction house's cut depends on the house that is open, 5 % in a faction's house and 15 % in a neutral one. The rate is written next to the amount. Before, 5 % was always used.
- The rate is corrected by the invoices of your own sales when they show another one.

## FreeAuction 0.3.1

- **Missing sales and purchases**: the game only announces a sale while that character is online. FreeAuction now also reads the invoices in your auction mail when you open the mailbox, and the sold auctions in My auctions. Each sale is counted once.
- A sale is no longer lost when the game says that the auction ended before it says that it was sold.
- **Full names**: each character is listed under its first name and surname, and two characters with the same first name have separate histories. Your existing records move to the full name. When two of your characters could own a record, it stays as it is, marked "older data".
- **Unknown item**: the name is found when the item is known, or from its mail.
- My auctions shows the price of one unit for a sold stack, not the price of the stack.

## FreeAuction 0.3.0

- **My auctions checks the current prices**: opening the page, or pressing Refresh, asks the auction house for the price of each item you have listed. Before, the position came from your last scan, which could be hours old.
- A new **Checked** column says when each price was read. An auction is marked Lowest or undercut only after its price was read during this visit; until then it says "Not checked".
- Your own auctions no longer count as an undercut when you list the same item at two prices, and each variant of an item is compared with the same variant.
- **Every search updates the known prices at once**: searches and listings opened on any page, in the game's own window or by another addon. Tooltips, the Sell page and your bags' value follow without a new scan.
- **Faster scan**: the next page is asked as soon as the game allows it. A long scan is no longer cut after 90 seconds; it stops only when the game gives no answer for 30 seconds.
- `/fah diag` also reports the price checks.

## FreeAuction 0.2.2

- **Drop-down lists in Free Hub**: clicking a line of an open list works again.

## FreeAuction 0.2.1

- **Buying commodities works**: Buy now asks the game for its final price, then FreeAuction shows it with **Confirm purchase** and **Cancel**. Before, the page announced a window of the game that never opened, and nothing was bought.
- The confirmation says when the price went up since the list was read, how long the price is held, and when you do not have enough gold. A price that expired, units already sold and a refusal by the game are said too, and nothing is bought.
- The sales history keeps the exact total you confirmed.
- **Selling all your units at once**: the quantity, and Max, now count every stack of the item in your bags. 36 leathers in two stacks leave in one posting.
- **Items that cannot be sold are left out**: what the game refuses, such as junkboxes, no longer appears on the Sell page, in its counts or in the list to post.
- Posting all the units of an item no longer closes the list to post before the next item.
- **A posting right after a cancel is no longer lost**: when the auction house was busy, the posting or the cancel was sent later and the game blocked it, which ended in "No answer from the game". You are now told at once to click again.
- **Narrower options**: rows, tabs and the side list are tighter, so the options fit in a much smaller Free Hub window.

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
