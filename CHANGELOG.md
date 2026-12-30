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
