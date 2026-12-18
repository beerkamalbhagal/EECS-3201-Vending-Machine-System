// The original testbench used AI assistance; this version also exercises the board controls.
`timescale 1ns/1ps  // Simulation delays are in nanoseconds with 1 ps precision.
module tb_vending;  // Simulation-only module with no external pins.
    localparam ACTION_CYCLES = 60;  // Shorten each timed vending state to 60 clocks for the test.
    localparam [2:0] ADMIN_KEY = 3'b101;  // Use the same 101 admin switch code as the real design.
    localparam [9:0] COIN_5   = 10'b0000000001;  // Turn on SW0 for a nickel.
    localparam [9:0] COIN_10  = 10'b0000000010;  // Turn on SW1 for a dime.
    localparam [9:0] COIN_25  = 10'b0000000100;  // Turn on SW2 for a quarter.
    localparam [9:0] COIN_100 = 10'b0000001000;  // Turn on SW3 for a loonie.
    localparam [9:0] COIN_200 = 10'b0000010000;  // Turn on SW4 for a toonie.
    localparam [9:0] VIEW_PRICE = 10'b0000100000;  // Set SW5 to select the price view.
    localparam [9:0] VIEW_BALANCE = 10'b0001000000;  // Set SW6 to select the balance view.
    localparam [9:0] VIEW_STOCK = VIEW_PRICE | VIEW_BALANCE;  // Set both SW6 and SW5 to select stock.
    localparam [9:0] VIEW_TALLY = 10'b0010000000;  // Set SW7 to select the net coin tally view.

    reg clk = 0;  // Drive the board clock from the testbench, starting low.
    reg [1:0] KEY = 2'b11;  // Both push buttons start released. These inputs are active low.
    reg [9:0] SW = 10'd0;  // Start with all slide switches down.
    wire [9:0] LEDR;  // Observe the ten LED outputs from the design.
    wire [7:0] H0, H1, H2, H3, H4, H5;  // Observe the eight electrical bits for each HEX display.
    wire [47:0] hex_display = {H5,H4,H3,H2,H1,H0};  // Pack all six displays in reading order for full-screen comparisons.

    vending_top #(.DEBOUNCE_CYCLES(4), .ACTION_CYCLES(ACTION_CYCLES))  // Run the real vending logic with shorter debounce and action delays.
        dut (.MAX10_CLK1_50(clk), .KEY(KEY), .SW(SW), .LEDR(LEDR),  // Name the device under test dut and wire its inputs and LEDs.
             .HEX0(H0), .HEX1(H1), .HEX2(H2), .HEX3(H3), .HEX4(H4), .HEX5(H5));  // Wire its six display outputs to the testbench.
    always #10 clk = ~clk;  // Toggle every 10 ns to create a 20 ns, 50 MHz clock.
    integer checks = 0;  // Count the number of checks executed.
    integer failures = 0;  // Count the checks that fail.

    task select_switches(input [9:0] switches);  // Set the switches and give the hardware logic time to sample them.
        begin  // Begin the switch stimulus.
            SW = switches;  // Drive the requested ten-bit switch pattern.
            repeat (10) @(negedge clk);  // Wait past the synchronizers and the short switch stability filter.
        end  // End the switch stimulus.
    endtask  // End the switch helper.

    task press(input integer key_number);  // Simulate a clean press and release of either board button.
        begin  // Begin a button press sequence.
            KEY[key_number] = 0;  // Drive the selected active-low button down.
            repeat (12) @(negedge clk);  // Hold it long enough to produce a debounced press.
            KEY[key_number] = 1;  // Release the button by driving it high.
            repeat (12) @(negedge clk);  // Let the release debounce before the next press.
        end  // End the button press sequence.
    endtask  // End the push-button helper.

    task finish_action;  // Provide a wait for the current action to settle.
        begin  // Begin the action wait.
            repeat (2 * ACTION_CYCLES) @(negedge clk);  // Advance through two timed intervals at falling clock edges.
        end  // End the action wait.
    endtask  // End the action helper.

    task enter_letter(input [4:0] letter);  // Enter one character in the admin name editor.
        begin  // Begin one letter entry.
            select_switches({ADMIN_KEY, 2'b00, letter});  // Keep the admin key set and put the letter on SW4 through SW0.
            press(0);  // Press KEY0 to shift the letter into the saved name.
        end  // End the letter entry.
    endtask  // End the name entry helper.

    task check(input [639:0] description, input condition);  // Report one check and track both passes and failures.
        begin  // Begin the check.
            checks = checks + 1;  // Increment the total number of checks.
            if (condition !== 1'b1) begin  // Treat anything other than a definite 1 as a failure, including X or Z.
                failures = failures + 1;  // Increment the failure count.
                $display("FAIL: %0s", description);  // Print the description of the failed check.
            end else begin  // The condition returned a definite 1.
                $display("PASS: %0s", description);  // Print the description of the passed check.
            end  // End the pass or fail decision.
        end  // End the check body.
    endtask  // End the assertion helper.

    function [7:0] digit_segments(input integer digit);  // Reference lookup for expected active-low digits with the dot off.
        begin  // Begin the digit conversion.
            case (digit)  // Select the electrical pattern for the expected decimal digit.
                0: digit_segments = 8'hC0;  // Expected HEX byte for 0.
                1: digit_segments = 8'hF9;  // Expected HEX byte for 1.
                2: digit_segments = 8'hA4;  // Expected HEX byte for 2.
                3: digit_segments = 8'hB0;  // Expected HEX byte for 3.
                4: digit_segments = 8'h99;  // Expected HEX byte for 4.
                5: digit_segments = 8'h92;  // Expected HEX byte for 5.
                6: digit_segments = 8'h82;  // Expected HEX byte for 6.
                7: digit_segments = 8'hF8;  // Expected HEX byte for 7.
                8: digit_segments = 8'h80;  // Expected HEX byte for 8.
                9: digit_segments = 8'h90;  // Expected HEX byte for 9.
                default: digit_segments = 8'hFF;  // A value outside 0 through 9 expects a blank.
            endcase  // End the reference lookup.
        end  // End the digit conversion.
    endfunction  // End the testbench digit function.

    task check_change(input integer cents);  // Verify the amount and denomination LEDs during one payout.
        integer toonies, loonies, quarters, dimes, nickels;  // Keep reference coin counts computed from the expected amount.
        reg [4:0] denomination_leds;  // Expected pattern for LEDR9 through LEDR5.
        reg [47:0] amount_display;  // Expected six-byte HEX pattern for rEt and the total.
        reg display_held;  // Remember whether the amount and LEDs stayed correct at each sample.
        reg [639:0] description;  // Hold formatted check text for the simulation log.
        begin  // Begin building the reference payout.
            toonies = cents / 200;  // Use integer division to find the expected toonies.
            loonies = (cents % 200) / 100;  // Check for a loonie in the money left after toonies.
            quarters = (cents % 100) / 25;  // Find the quarters in the cents left after whole dollars.
            dimes = ((cents % 100) % 25) / 10;  // Find the dimes in the cents left after quarters.
            nickels = (((cents % 100) % 25) % 10) / 5;  // Find the nickels in the cents left after dimes.
            denomination_leds = {toonies != 0, loonies != 0, quarters != 0,  // Set the high LED bits for toonies, loonies, and quarters.
                                 dimes != 0, nickels != 0};  // Set the low denomination LED bits for dimes and nickels.
            amount_display = {24'hAF8687, digit_segments(cents / 100) & 8'h7F,  // Expect rEt and the dollars digit. Clear the active-low dot bit.
                              digit_segments((cents % 100) / 10), digit_segments(cents % 10)};  // Add the tens and ones digits of the cents remainder.
            $sformat(description, "return screen reads rEt%0d.%02d", cents / 100, cents % 100);  // Format the payout label.
            check(description, LEDR[1:0] == 2'b10 && LEDR[9:5] == denomination_leds &&  // Require the return LED and the expected denomination LEDs.
                               hex_display == amount_display);  // Also compare all six displays to the expected return screen.
            display_held = 1'b1;  // Start the continuity check with a passing result.
            repeat (ACTION_CYCLES) begin  // Watch for one full interval across the return-state transition.
                @(negedge clk);  // Sample at the falling edge so the rising-edge updates have settled.
                display_held = display_held && LEDR[1:0] == 2'b10 &&  // A missed payout LED causes the continuity result to fail.
                               LEDR[9:5] == denomination_leds && hex_display == amount_display;  // Compare the LEDs and HEX bytes.
            end  // End the per-clock sampling loop.
            $sformat(description, "rEt%0d.%02d and denomination LEDs stay on through the return",  // Build the check label for the continuity result.
                     cents / 100, cents % 100);  // Insert the expected dollars and cents into the label.
            check(description, display_held);  // Report the result of checking all sampled clocks.
        end  // End the payout check body.
    endtask  // End the payout assertion helper.

    task set_price_and_stock(input [6:0] price_units, input [6:0] quantity);  // Set a price in 5-cent units and a stock quantity using board controls.
        begin  // Begin the admin setup sequence.
            select_switches({ADMIN_KEY, price_units});  // Enter admin mode and put the price units on the lower seven switches.
            press(1);  // Advance from NAME to PRICE with KEY1.
            press(0);  // Save the price with KEY0.
            press(1);  // Advance from PRICE to STOCK with KEY1.
            select_switches({ADMIN_KEY, quantity});  // Set the lower seven switches to the desired stock.
            press(0);  // Save the stock with KEY0.
            select_switches(10'd0);  // Clear the switches to leave admin mode.
        end  // End the admin setup sequence.
    endtask  // End the configuration helper.

    integer change_due;  // Hold the expected change amount for the exhaustive overpayment loop.

    // Run the scenarios through the same board controls as a real user. The dut references check
    // internal registers alongside the LED and HEX outputs.
    initial begin  // Execute the vending machine scenarios in order.
        repeat (10) @(negedge clk);  // Let the initial states and board inputs settle.
        check("power-up sold out", LEDR[2] && dut.stock == 0);  // Check the sold-out LED and the initial inventory.

        select_switches({ADMIN_KEY, 7'd0});  // Raise the admin key switches while sold out.
        check("admin enters NAME", dut.astate == 1 && LEDR[4]);  // Check the NAME state code and the active-admin LED.
        enter_letter(5'd19);  // Shift in S.
        enter_letter(5'd15);  // Shift in O.
        enter_letter(5'd4);  // Shift in D.
        enter_letter(5'd1);  // Shift in A.
        enter_letter(5'd0);  // Shift in a blank to fill all five name slots.
        check("admin stores SODA", dut.name == {5'd19, 5'd15, 5'd4, 5'd1, 5'd0});  // Compare every stored letter code.
        press(1);  // Press KEY1 to advance the menu.
        check("admin enters PRICE", dut.astate == 2);  // Check the PRICE state code.
        press(1);  // Press KEY1 again to reach STOCK.
        select_switches({ADMIN_KEY, 7'd3});  // Keep the key set and put 3 on the stock switches.
        press(0);  // Press KEY0 to save stock.
        check("admin stocks 3 items", dut.astate == 3 && dut.stock == 3 && !LEDR[2]);  // Confirm the stock edit clears the sold-out indication.

        select_switches(COIN_200);  // Leave admin mode and select the 200-cent coin.
        press(0);  // Try paying while the saved price is still zero.
        check("unconfigured price cannot vend", !LEDR[0] && dut.stock == 3 && dut.n200 == 0);  // Check that stock and the toonie tally stay untouched.

        select_switches({ADMIN_KEY, 7'd10});  // Re-enter admin with ten 5-cent price units selected.
        press(1);  // Advance from NAME to PRICE.
        press(0);  // Save the selected price with KEY0.
        check("admin sets 50-cent price", dut.price == 50);  // Check that ten units were converted to 50 cents.
        select_switches(10'd0);  // Return to idle customer view with the switches down.
        check("key removed, default view shows SODA", !LEDR[4] && dut.g4 == 6'd18 &&  // Check admin is off and the first glyph is S.
              dut.g3 == 6'd14 && dut.g2 == 6'd3 && dut.g1 == 6'd0);  // Compare the O, D, and A glyphs by code.
        select_switches(VIEW_PRICE);  // Select the saved-price display.
        check("price display reads 50", H1 == 8'h92 && H0 == 8'hC0);  // Expect the bit patterns for 5 and 0 in the rightmost displays.
        select_switches(VIEW_STOCK);  // Select the quantity display.
        check("customer quantity view reads QTY 3", {H5,H4,H3,H2,H1,H0} == 48'h988791FFFFB0);  // Compare HEX5 through HEX0 to QTY, two blanks, and 3.
        select_switches(VIEW_STOCK | COIN_25);  // Select stock view and a quarter together.
        check("quantity view shows the selected coin next to stock", {H5,H4,H3,H2,H1,H0} == 48'hFFA49298FFB0);  // Expect 25 Q 3.

        select_switches(COIN_5);  // Select a nickel with the default customer view.
        check("SW0 previews 5 cents and quantity 3", {H5,H4,H3,H2,H1,H0} == 48'hFFFF9298FFB0);  // Expect 5 and Q 3 on the displays.
        select_switches(COIN_10);  // Select a dime without pressing KEY0.
        check("SW1 previews 10 cents and quantity 3", {H5,H4,H3,H2,H1,H0} == 48'hFFF9C098FFB0);  // Expect 10 and Q 3 on the displays.
        select_switches(COIN_25);  // Select a quarter without pressing KEY0.
        check("SW2 previews 25 cents and quantity 3", {H5,H4,H3,H2,H1,H0} == 48'hFFA49298FFB0);  // Expect 25 and Q 3 on the displays.
        select_switches(COIN_100);  // Select a loonie without pressing KEY0.
        check("SW3 previews 100 cents and quantity 3", {H5,H4,H3,H2,H1,H0} == 48'hF9C0C098FFB0);  // Expect 100 and Q 3 on the displays.
        select_switches(COIN_200);  // Select a toonie without pressing KEY0.
        check("SW4 previews 200 cents and quantity 3", {H5,H4,H3,H2,H1,H0} == 48'hA4C0C098FFB0);  // Expect 200 and Q 3 on the displays.
        check("previewing coins does not add credit or vend", dut.balance == 0 && dut.stock == 3 && !LEDR[0]);  // Idle with three items.

        select_switches(10'd0);  // Clear the denomination switches.
        press(0);  // Attempt to insert a coin with no denomination selected.
        check("no switch selected adds nothing", dut.balance == 0 && !LEDR[0]);  // Check that the balance and vend LED stay at zero.
        select_switches(COIN_25 | COIN_100);  // Select two coin types at once to create an invalid pattern.
        press(0);  // Attempt to insert that invalid selection.
        check("multiple switches selected add nothing", dut.balance == 0 && dut.stock == 3);  // Check zero credit and all three items in stock.
        select_switches(VIEW_TALLY | COIN_100);  // Switch to tally view with the loonie selected.
        press(0);  // Attempt to insert a coin from the tally view.
        check("coin count view cannot take a payment", dut.balance == 0 && dut.stock == 3 && dut.n100 == 0);  // Credit and tally stay zero.

        select_switches(COIN_5);  // Prepare a valid nickel selection for the bounce test.
        KEY[0] = 0;  // Start a brief low pulse on the payment key.
        repeat (2) @(negedge clk);  // Keep the pulse shorter than the four-clock debounce setting.
        KEY[0] = 1;  // Release the key before the new level is accepted.
        repeat (12) @(negedge clk);  // Wait for the filtered input to settle.
        check("button bounce shorter than the debounce is ignored", dut.balance == 0);  // Check that the short pulse gave zero credit.

        KEY[0] = 0;  // Begin another KEY0 press with the nickel selected.
        repeat (2) @(negedge clk);  // Wait just two clocks before switching denominations.
        SW = COIN_10;  // Change the selection to a dime while the press debounces.
        repeat (12) @(negedge clk);  // Hold the key long enough that the press itself is valid.
        KEY[0] = 1;  // Release the payment key.
        repeat (12) @(negedge clk);  // Let the button conditioner recognize the release.
        check("moving a coin switch during KEY0 debounce adds nothing", dut.balance == 0);  // Check that the unsettled selection was rejected.

        select_switches(COIN_5);  // Select a nickel and wait for the switches to settle.
        press(0);  // Insert the nickel with one debounced KEY0 press.
        check("SW0 credits 5 cents once", dut.balance == 5 && dut.n5 == 1);  // Check the five cents of credit and the nickel tally.
        select_switches(COIN_10);  // Select a dime next.
        press(0);  // Insert that dime with KEY0.
        check("SW1 adds 10 cents to the balance", dut.balance == 15 && dut.n10 == 1);  // Check 15 cents of credit and one counted dime.
        select_switches(COIN_25);  // Select a quarter next.
        press(0);  // Insert the quarter with KEY0.
        check("SW2 adds 25 cents without dispensing", dut.balance == 40 && dut.stock == 3 && !LEDR[0]);  // 40 cents is below the price.
        check("coin and quantity remain visible during payment", {H5,H4,H3,H2,H1,H0} == 48'hFFA49298FFB0);  // Expect 25 Q 3.
        select_switches(10'd0);  // Clear the coin selection to see the active balance.
        check("lowering the coin switch displays BAL 40", dut.g5 == 6'd1 && H1 == 8'h99 && H0 == 8'hC0);  // Check B on the left and 40 on the right.
        select_switches(VIEW_BALANCE | COIN_10);  // Select balance view while a dime switch is up.
        check("explicit balance view reads 40", dut.g5 == 6'd1 && H1 == 8'h99 && H0 == 8'hC0);  // Check that explicit balance view still displays 40.

        KEY = 2'b00;  // Press both active-low buttons at the same time.
        repeat (12) @(negedge clk);  // Hold both keys past the debounce threshold.
        KEY = 2'b11;  // Release both keys together.
        repeat (12) @(negedge clk);  // Give the key conditioners enough time to register release.
        check("refund wins over coin insertion when both buttons are pressed",  // Test priority when refund and insertion arrive together.
              LEDR[1] && !LEDR[0] && dut.stock == 3 && dut.balance == 0 && dut.change_amt == 40);  // Refund all 40 cents.
        check_change(40);  // Verify rEt0.40 and its denomination LEDs.
        finish_action;  // Wait for the return to finish.
        check("refund settles the affected coin tallies", dut.n5 == 0 && dut.n10 == 0 && dut.n25 == 0);  // All three net counts are zero.

        select_switches(COIN_25);  // Choose a quarter for the held-button test.
        KEY[0] = 0;  // Hold KEY0 down instead of using a short helper press.
        repeat (40) @(negedge clk);  // Wait many more cycles than the debounce threshold.
        check("holding KEY0 credits a single quarter", dut.balance == 25 &&  // Check that the long press produced just 25 cents.
              dut.n25 == 1 && dut.stock == 3 && !LEDR[0]);  // Check one accepted quarter and three items still in stock.
        KEY[0] = 1;  // Release KEY0 so another press can be recognized.
        repeat (12) @(negedge clk);  // Allow the release to debounce.
        press(0);  // Press KEY0 again while the quarter remains selected.
        check("repeated selection gives exact 50-cent vend", LEDR[0] &&  // At 50 cents, check that the vend LED is on.
              dut.stock == 2 && dut.balance == 0 && dut.change_amt == 0);  // Confirm one item left stock with zero credit and zero change.
        finish_action;  // Wait for the timed vend to finish.
        check("exact payment returns to idle", dut.pstate == 0 && !LEDR[1]);  // Check the idle state and the inactive return LED.
        check("quantity on the payment screen drops to 2", {H5,H4,H3,H2,H1,H0} == 48'hFFA49298FFA4);  // Expect 25 Q 2.

        select_switches(COIN_100);  // Select a 100-cent coin for the 50-cent overpayment.
        press(0);  // Insert the loonie.
        check("SW3 vends with a loonie", LEDR[0] && dut.stock == 1 && dut.change_amt == 50);  // Check one vend and a 50-cent change amount.
        repeat (ACTION_CYCLES) @(negedge clk);  // Wait through the vend interval into the return.
        press(0);  // Try a second insertion while the return is active.
        check("coin presses during the return amount screen add no credit", dut.n100 == 1 &&  // Require the loonie tally to count just one insertion.
              dut.balance == 0 && dut.stock == 1);  // Check zero credit and one item remaining.
        select_switches(VIEW_TALLY | COIN_100);  // Change to tally view during the return.
        check_change(50);  // Verify that rEt0.50 still has display priority.
        finish_action;  // Wait for the return to finish.

        select_switches(COIN_200);  // Select a 200-cent coin for the next purchase.
        press(0);  // Insert the toonie.
        check("SW4 vends with a toonie", LEDR[0] && dut.stock == 0 && dut.change_amt == 150);  // Check the last item vends and the payout is 150 cents.
        press(0);  // Try inserting again while the vend interval is active.
        check("coin presses during dispensing add no credit", dut.n200 == 1 && dut.balance == 0);  // One toonie counted.
        repeat (ACTION_CYCLES) @(negedge clk);  // Wait until the change interval.
        check_change(150);  // Verify rEt1.50 and the loonie and quarter return LEDs.
        finish_action;  // Wait for the return to finish.
        check("last item shows quantity 0 alongside the selected coin",  // Check the display with the machine now sold out.
              LEDR[2] && {H5,H4,H3,H2,H1,H0} == 48'hA4C0C098FFC0);  // Expect LED2 and the toonie preview beside Q 0.
        select_switches(10'd0);  // Clear the selected denomination.
        check("sold-out message appears with no coin selected", LEDR[2] && dut.g4 == 6'd4);  // Check LED2 and the leading E of EMPTY.
        select_switches(COIN_25);  // Choose a quarter while inventory is empty.
        press(0);  // Try to pay even though the machine is sold out.
        check("sold-out machine rejects payment", LEDR[2] && dut.balance == 0 && dut.n25 == -8'sd2);  // Zero credit and tally at -2.

        select_switches(VIEW_TALLY | COIN_200);  // Inspect the net toonie count using SW7 and SW4.
        check("toonie coin count displays 1", H1 == 8'hFF && H0 == 8'hF9);  // Check blank tens and a 1 in the ones position.
        select_switches(VIEW_TALLY | COIN_25);  // Inspect the net quarter count using SW7 and SW2.
        check("quarter coin count displays -2", H1 == 8'hBF && H0 == 8'hA4);  // Check the minus sign and a 2 in the rightmost positions.

        select_switches({ADMIN_KEY, 7'd12});  // Enter admin with a stock preview of 12.
        press(1);  // Advance from NAME to PRICE.
        press(1);  // Advance from PRICE to STOCK.
        press(0);  // Save the restock quantity.
        check("admin can restock after a sellout", dut.stock == 12 && !LEDR[2]);  // Check the new inventory and the inactive sold-out LED.
        select_switches(COIN_25);  // Drop the admin key and preview a quarter.
        check("both digits of quantity 12 fit next to the coin value", {H5,H4,H3,H2,H1,H0} == 48'hFFA49298F9A4);  // Expect 25 Q 12.
        select_switches({ADMIN_KEY, 7'd1});  // Enter admin with a stock preview of one.
        press(1);  // Advance from NAME to PRICE.
        press(1);  // Advance from PRICE to STOCK.
        press(0);  // Set the stock to one item.
        press(1);  // Advance from STOCK to FREE.
        press(0);  // Press KEY0 to test the dispenser.
        check("admin FREE dispenses without payment", LEDR[0] && dut.stock == 0 &&  // Check the dispense LED and empty stock.
              dut.change_amt == 0 && dut.n200 == 1);  // Check zero change and the same toonie tally after the free vend.
        finish_action;  // Wait for the free dispense to finish.
        check("last free dispense also leaves machine sold out", LEDR[2]);  // Check the sold-out indication after dispensing the last item.

        select_switches(10'h3FF);  // Raise all ten switches for the factory reset code.
        press(1);  // Trigger the factory reset with KEY1.
        check("factory reset clears machine and coin counts", dut.stock == 0 && dut.price == 0 &&  // Check that stock and price clear.
              dut.balance == 0 && dut.name == 0 && dut.n25 == 0 && dut.n200 == 0);  // Also check the balance, name, and sampled coin tallies.

        // The last coin is at most 200 cents, and before the sale at least
        // 5 cents is still owed. A single toonie can exercise all positive
        // overpayments, including 50 cents on a 150-cent item.
        for (change_due = 5; change_due < 200; change_due = change_due + 5) begin  // Test every positive overpayment from 5 to 195 cents in 5-cent steps.
            set_price_and_stock((200 - change_due) / 5, 7'd2);  // Choose a price that makes this change due on a toonie payment.
            select_switches(COIN_200);  // Select a toonie after exiting the admin menu.
            press(0);  // Insert the toonie.
            check("overpayment vends one item and clears the balance", LEDR[1:0] == 2'b01 &&  // Vend LED on, return LED off.
                  dut.stock == 1 && dut.balance == 0 && dut.change_amt == change_due);  // Check stock, credit, and payout.
            repeat (ACTION_CYCLES) @(negedge clk);  // Wait until the return display is active.
            check_change(change_due);  // Verify the exact return amount and denomination LEDs.
            finish_action;  // Wait until the machine is ready for the next price.
        end  // End one trial in the overpayment loop.

        set_price_and_stock(7'd30, 7'd2);  // Configure a 150-cent item with two in stock.
        select_switches(COIN_25);  // Select a quarter for a partial payment.
        press(0);  // Insert the quarter.
        check("underpayment preserves credit and waits for more coins", LEDR[1:0] == 2'b00 &&  // Check that neither the vend nor the return LED is on yet.
              dut.balance == 25 && dut.stock == 2);  // Check that 25 cents is retained and both items are in stock.
        select_switches(COIN_200);  // Select a toonie to complete the mixed payment.
        press(0);  // Insert it for a running total of 225 cents.
        check("mixed coins vend using the accumulated total", LEDR[0] && dut.stock == 1 &&  // Check that one item dispenses.
              dut.change_amt == 75);  // Check the 75 cents left after subtracting the price.
        repeat (ACTION_CYCLES) @(negedge clk);  // Wait for the return interval.
        check_change(75);  // Verify rEt0.75 and the quarter LED.
        finish_action;  // Wait for the change payout to finish.

        set_price_and_stock(7'd40, 7'd2);  // Set the price to 200 cents to test exact payment after a payout.
        select_switches(COIN_200);  // Select a toonie that matches the price.
        press(0);  // Insert the toonie.
        check("exact payment after overpayment vends once", LEDR[1:0] == 2'b01 &&  // Check the vend LED and the inactive return LED.
              dut.stock == 1 && dut.change_amt == 0);  // Check one remaining item and a new change amount of zero.
        repeat (ACTION_CYCLES) @(negedge clk);  // Wait until the dispense interval has passed.
        check("exact payment skips the return display", LEDR[1:0] == 2'b00 &&  // Verify both action LEDs are off after the exact payment.
              hex_display == 48'hA4C0C098FFF9);  // Expect the normal 200 Q 1 preview on HEX.

        set_price_and_stock(7'd127, 7'd2);  // Set the maximum price of 635 cents and stock two items.
        select_switches(COIN_200);  // Select a toonie to build a balance near the limit.
        repeat (3) press(0);  // Insert three toonies for a total of 600 cents.
        select_switches(COIN_25);  // Select a quarter.
        press(0);  // Insert it to bring the balance to 625 cents.
        select_switches(COIN_5);  // Select a nickel.
        press(0);  // Insert it to bring the balance to 630 cents.
        check("630-cent balance stays below the maximum price", dut.balance == 630 &&  // Check the highest partial balance below the configured price.
              dut.stock == 2 && LEDR[1:0] == 2'b00);  // Confirm both items are still in stock and both action LEDs are off.
        press(1);  // Press KEY1 to refund the full credit.
        check_change(630);  // Verify rEt6.30 and the corresponding coin LEDs.
        finish_action;  // Wait until the refund is finished.
        check("refund clears the balance and leaves both items in stock", dut.balance == 0 &&  // Confirm the balance is cleared.
              dut.stock == 2 && LEDR[1:0] == 2'b00);  // Check that both items are still in stock and the action LEDs are off.

        if (failures == 0)  // Choose the summary based on the total failure count.
            $display("ALL %0d CHECKS PASSED", checks);  // Report the number of checks that all passed.
        else  // Use the failure summary if any check failed.
            $display("%0d OF %0d CHECKS FAILED", failures, checks);  // Print the failure count and total number of checks.
        $finish;  // Stop the simulation after all scenarios have run.
    end  // End the test scenario sequence.
endmodule  // End the vending machine testbench.
