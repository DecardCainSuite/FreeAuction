<p align="center"><img src="curseforge/images/FreeAuction-logo-400.png" width="120" alt="FreeAuction logo"></p>
<h1 align="center">FreeAuction</h1>
<p align="center">Shopping lists with filters, guided posting of your bags, undercut check, sales history and scanned prices in tooltips, in a tab of the auction house.</p>
<p align="center"><a href="https://www.curseforge.com/wow/addons/freeauction"><b>Download on CurseForge</b></a> · version <b>0.5.1</b> · WoW Forever (1.60.1) · <code>/fah</code></p>

![FreeAuction](curseforge/images/fauc_1.png)

## Screenshots

<table>
<tr>
<td width="50%" valign="top"><img src="curseforge/images/fauc_2.png" alt="Buy from your shopping lists"><br><b>Buy from your shopping lists</b><br><sub>Say how many you want of each item, then search the whole list in one click.</sub></td>
<td width="50%" valign="top"><img src="curseforge/images/fauc_9.png" alt="A shopping list from Wowhead"><br><b>A shopping list from Wowhead</b><br><sub>Copy the reagents of a craft, paste them in the game, and your list is ready.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="curseforge/images/fauc_3.png" alt="Filters that stay with the search"><br><b>Filters that stay with the search</b><br><sub>Category, rarity, level, price and more, saved in your shopping lists.</sub></td>
<td width="50%" valign="top"><img src="curseforge/images/fauc_4.png" alt="Post your bags, item by item"><br><b>Post your bags, item by item</b><br><sub>Each item opens with its quantity and price ready. Sell in lots with one click on Post for each.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="curseforge/images/fauc_10.png" alt="Your way to sell, set once"><br><b>Your way to sell, set once</b><br><sub>Your usual quantity, duration and price: every item opens with them.</sub></td>
<td width="50%" valign="top"><img src="curseforge/images/fauc_5.png" alt="Know when you are undercut"><br><b>Know when you are undercut</b><br><sub>Your auctions next to the current lowest price.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="curseforge/images/fauc_6.png" alt="What you sold, day by day"><br><b>What you sold, day by day</b><br><sub>Totals, a chart per day and every operation, for each character.</sub></td>
<td width="50%" valign="top"><img src="curseforge/images/fauc_7.png" alt="Scan once, see prices anywhere"><br><b>Scan once, see prices anywhere</b><br><sub>The lowest scanned price in item tooltips, and what your bags are worth.</sub></td>
</tr>
<tr>
<td width="50%" valign="top"><img src="curseforge/images/fauc_8.png" alt="Your sales chart, anywhere"><br><b>Your sales chart, anywhere</b><br><sub>Open it with /fah away from the auction house, or in Free Hub.</sub></td>
</tr>
</table>

The auction house of WoW Forever in one clear window: shopping lists, guided posting, an undercut check and your sales history. It opens as a **tab in the game's own auction house**.

## Buy

- **Shopping lists**: keep the items you buy often and search a whole list in one click. Say how many you want of each: the quantity is filled in when you open the item. Recent searches are kept too.
- **List from Wowhead**: copy the reagents of a craft on its Wowhead page, paste them in the game, check the result, and the shopping list is made with every item and its quantity.
- **Search filters**: category, rarity, level, item level, price range and exact name. A search saved in a list keeps its filters.
- Every result shows the quantity available, the lowest price and the gap to your last scan.
- Open an item to see its current offers, set the quantity and check the total before you buy.
- For commodities, the final price of the game is shown and you confirm it before anything is bought. For equipment the price is read again first, and the purchase is refused if it changed.

## Sell

- Your bags by category, with what is ready to post, already listed or ignored.
- Choose an item to see its current offers, the deposit and what you will receive.
- The price is set **one copper under the lowest offer**, and matches it when that offer is yours. You can always type your own.
- **Selling defaults**: set your usual quantity per auction (Max, 5, 10 or your own number), duration and price once in Options. Every item opens with them, and you can still change them before you post.
- **Post the list** goes through your items one by one: click **Post** or **Skip**.

## My auctions

- Your running auctions against the current lowest price, read when you open the page and when you press Refresh. Each row says when its price was read, and only a price read during this visit counts as an undercut.
- Show only the undercut ones, and cancel an auction from the same page.

## Sales

- What you sold and bought, for each character, over the last 7, 14 or 30 days.
- Sales made while you were away are read from your auction mail when you open the mailbox.
- Totals, a chart per day and the list of operations.

## Scan and tooltips

- Press **Scan now** with the auction house open. Nothing scans on its own.
- Item tooltips then show the lowest known price and its age. Every search you make also updates the prices it reads, without a new scan. A tooltip never sends a request to the auction house.
- The Scan page also shows what your bags are worth at the known prices.

## Auction house tabs

- The tabs that addons add under the auction house become one icon per addon. Click an icon to open its tabs.
- It works with every addon that uses LibAHTab, such as Auctionator and TradeSkillMaster. You can turn it off in Options.

## Low-price warning

- Posting below a share of the lowest known price prints a warning, with an optional sound. The default is 80 %, and you can set it in Options.
- It is only a warning: the posting is never blocked or changed.

## Commands

- `/fah` opens the window
- `/fah buy`, `/fah sell`, `/fah mine`, `/fah sales` open a page
- `/fah options` opens the settings
- `/fah scan` starts a scan
- `/fah diag` prints a diagnostic to join to a bug report

## Free Hub

FreeAuction works on its own. With **Free Hub** installed, its options, profiles and sales chart open inside the hub next to the other Free addons, and a single minimap button replaces theirs.

## Notes

- Built for WoW Forever.
- The addon never buys, posts or cancels by itself: each action starts with your click.
- A scan reads the auction house page by page and waits for the game's throttle. A scan the game interrupts keeps the prices it already read.
- Prices and sales are saved on your computer only.
- Bug reports and ideas are welcome in the comments.

## Credits

Shared libraries: LibStub, CallbackHandler-1.0, LibDataBroker-1.1, LibDBIcon-1.0 and the LibFree libraries of the suite.
