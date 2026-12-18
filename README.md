# EECS 3201 DE10-Lite vending machine

## Open and program

1. Extract this ZIP and open `vending_top.qpf` in Quartus Prime. The project targets the DE10-Lite MAX 10 device `10M50DAF484C7G` and includes the 50 MHz clock and board pin assignments.
2. To build the project, choose **Processing → Start Compilation**. The built file is `output_files/vending_top.sof`. The Tcl entry point is `quartus_sh -t vending_machine.tcl compile`.
3. Connect the board by its USB programming cable and put all switches down. In **Tools → Programmer**, select **USB-Blaster** under **Hardware Setup**. Add `output_files/vending_top.sof`, check **Program/Configure**, and click **Start**. A successful load reaches 100%.

## Set up a 50-cent demo

1. Raise **SW9 and SW7** with **SW8 down**. The machine enters the admin name state when idle or sold out.
2. Enter the product name. With **SW4–SW0**, set each letter's number and press **KEY0** to save it. Use A=1 through Z=26, and 0 for a blank. For `SODA`, enter 19, 15, 4, 1, 0.
3. Press **KEY1** for price. With **SW6–SW0**, set the number of 5¢ units. For 50¢, raise only **SW3 and SW1** among these seven switches. Press **KEY0** to save. A price of zero disables customer payments.
4. Press **KEY1** for stock. Set the quantity with **SW6–SW0**. For 3 items, raise only **SW1 and SW0** among these seven switches. Press **KEY0** to save. One more **KEY1** goes to **FREE**, where **KEY0** tests dispensing one item.
5. Put all switches down to leave admin mode.

## Insert coins

Raise exactly one of SW0–SW4. Press and release **KEY0** once per coin. Leave the same switch up to insert another coin of that value. Lower it before selecting a different coin. **KEY1** returns any outstanding balance.

| Switch | Coin |
|---|---:|
| SW0 | 5¢ |
| SW1 | 10¢ |
| SW2 | 25¢ |
| SW3 | $1 |
| SW4 | $2 |

With **SW5, SW6, and SW7 down**, raising a single coin switch immediately previews its value in cents on **HEX5–HEX3**. **HEX2–HEX0** show `Q` and the quantity remaining. For example, `25 Q 3` means a quarter is selected and 3 items are in stock. The preview appears before you press **KEY0** and continues while the coin is selected.

The customer display uses **SW6 SW5** to switch views.

| SW6 SW5 | Display |
|---|---|
| 00 | Selected coin and quantity. With the coin switches down, show the name or active balance. |
| 01 | Price in cents |
| 10 | Balance in cents |
| 11 | Quantity, with the coin value on the left when one is selected |

Raise **SW7** in customer mode to inspect the selected denomination's net coin count. Lower it to resume inserting coins.

For a 50¢ item with 3 in stock, raise **SW2** to see `25 Q 3` and press **KEY0** to insert the coin. Raise **SW6** on its own to read `BAL 25`, then lower **SW6** to return to the coin and quantity display. Release and press **KEY0** again to vend one item. After `ENJOY`, the display shows `25 Q 2`.

With stock exhausted, **LEDR2** lights. The customer display shows `Q 0` beside a selected coin or `EMPTY` when the coin switches are down.

## Test returned change

1. Set the price to **$1.50** and stock at least one item. In the admin price screen, raise **SW4, SW3, SW2, and SW1** among the seven price switches to enter 30 units of 5¢. Press **KEY0** to save the price, then set stock and exit admin mode.
2. In customer mode, raise only **SW4** and press **KEY0** to insert $2. The board shows `ENJOY` while dispensing one item.
3. The board shows `rEt0.50` for the full return. **LEDR7** lights to indicate that the 50¢ is returned in quarters.

**LEDR9-LEDR5** indicate which denominations are returned in **$2, $1, 25¢, 10¢, 5¢** order. Exact payment skips the return display. A **KEY1** refund shows `rEt` with the full outstanding balance.

## Source and simulation

- `vending_top.v` decodes the five coin switches, checks that the selection is stable at the debounced button pulse, and updates the payment or admin state.
- `vending_lib.v` contains the button, display, change-making, and tally logic.
- `tb_vending.v` is the simulation top. Compile both source files and the testbench in the simulator and run `tb_vending` to completion. The Quartus project builds the two hardware source files.
