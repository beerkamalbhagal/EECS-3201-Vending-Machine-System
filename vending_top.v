//==============================================================
// AI assitance: The following file summary was generated with Claude
// vending_top.v  -  Vending machine for the Terasic DE10-Lite
//
// USER MODE (admin key absent)
//   SW0=5c  SW1=10c  SW2=25c  SW3=$1  SW4=$2. Raise exactly one.
//   KEY0     insert the selected coin; release and press again to repeat
//   KEY1     refund the current balance
//   SW[6:5]  display view: 00=name/payment 01=price 10=balance 11=stock
//            With a coin selected in 00 or 11, see its value in cents
//            on HEX5:3 and Q (remaining quantity) on HEX2:0.
//            In 00, lower the coin switches to see an active balance.
//   SW[7]=1  COIN COUNT view: use the same denomination switches to inspect
//            net coins held (insertion is disabled in this view).
//   CHANGE   rEt0.50 shows the total for the full return.
//
// ADMIN MODE (key = SW[9:7] set to 101, machine must be idle)
//   KEY1     next admin state:  NAME -> PRICE -> STOCK -> FREE -> NAME
//   KEY0     latch / act in the current admin state
//   NAME     SW[4:0] = letter: 0 = blank, 1..26 = A..Z, 27..31 = blank.
//            Each KEY0 shifts one letter in (5 letters = full name).
//   PRICE    SW[6:0] x 5 cents (1 = 5c, 2 = 10c ... max 635c).
//            Price 0 disables customer payments until a price is set.
//   STOCK    SW[6:0] items, clamped to 99
//   FREE     KEY0 dispenses one item for free (spring test)
//
// FACTORY RESET: put ALL 10 switches up, then press KEY1.
//   Clears name, price, stock, balance and coin counts.
//
// LEDs: 0 spring/vend  1 change out  2 sold out  3 key seen  4 admin
//       normal: 5 NAME 6 PRICE 7 STOCK 8 FREE  9 money inserted
//       while returning change, LEDR[9:5] show which coins come back:
//       9=$2  8=$1  7=quarter  6=dime  5=nickel
// Sold out: coins are not accepted at all (ignored).
//
// FSMs: payment FSM = MEALY, admin FSM = MOORE
//==============================================================
module vending_top #(  // Top-level module Quartus connects to the board.
    parameter DEBOUNCE_CYCLES   = 500_000,  // Wait 10 ms for a button to settle at 50 MHz.
    parameter ACTION_CYCLES     = 100_000_000  // Hold each timed state for 2 seconds at 50 MHz.
)(  // Start the board I/O declarations.
    input         MAX10_CLK1_50,  // 50 MHz oscillator on the DE10-Lite.
    input  [1:0]  KEY,  // Active-low buttons. A pressed button reads 0.
    input  [9:0]  SW,  // Ten slide switches. An up switch reads 1.
    output [9:0]  LEDR,  // Ten red LEDs. A 1 lights an LED.
    output [7:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5  // Six displays with seven segments and a decimal point each.
);  // End the board I/O declarations.
    wire clk = MAX10_CLK1_50;  // Use a short name for the board clock.

    // Letter codes
    localparam [5:0] G_A = 6'd0, G_B = 6'd1, G_C = 6'd2, G_D = 6'd3, G_E = 6'd4,  // 6-bit glyph codes for A through E.
							G_F = 6'd5, G_G = 6'd6, G_H = 6'd7, G_I = 6'd8, G_J = 6'd9,  // Codes for F through J.
							G_K = 6'd10, G_L = 6'd11, G_M = 6'd12, G_N = 6'd13, G_O = 6'd14,  // Codes for K through O.
							G_P = 6'd15, G_Q = 6'd16, G_R = 6'd17, G_S = 6'd18, G_T = 6'd19,  // Codes for P through T.
							G_U = 6'd20, G_V = 6'd21, G_W = 6'd22, G_X = 6'd23, G_Y = 6'd24,  // Codes for U through Y.
							G_Z = 6'd25, G_DASH = 6'd42, G_BL = 6'h3F;  // Codes for Z, the minus sign, and a blank.

    // Return name letter code: 1..26 = A..Z, anything else = blank 
    function [5:0] nameg(input [4:0] i);  // Convert a 5-bit name entry into a 6-bit glyph.
        nameg = (i >= 5'd1 && i <= 5'd26) ? {1'b0, i - 5'd1} : G_BL;  // Translate 1 through 26 to 0 through 25. Blank other values.
    endfunction  // End the name-to-glyph conversion.

	 // t = tens, o = ones
	 // 2 digits * 6 bits = 12 bits needed
    // The decoder uses glyphs 32 through 41 for digits 0 through 9.
    function [11:0] num2(input [3:0] t, input [3:0] o);  // Pack the tens and ones glyphs into 12 bits.
        num2 = { (t == 4'd0) ? G_BL : {2'b10, t}, {2'b10, o} };  // Blank a leading zero. A binary 10 prefix makes the code 32 plus the digit.
    endfunction  // End the two-digit formatting.

	 // h = hundreds, t = tens, o = ones
	 // 3 digits * 6 bits = 18 bits needed
    function [17:0] num3(input [3:0] h, input [3:0] t, input [3:0] o);  // Pack hundreds, tens, and ones glyphs into 18 bits.
        num3 = { (h == 4'd0) ? G_BL : {2'b10, h},  // Leave the hundreds position blank for values below 100.
                 (h == 4'd0 && t == 4'd0) ? G_BL : {2'b10, t},  // Hide the tens zero only when it would lead the number.
                 {2'b10, o} };  // Always show the ones digit, even for a value of zero.
    endfunction  // End the three-digit formatting.
 
    // input synchronizers
	 // sw_f = first register, sw_s = second register
	 
	 // Nonblocking is used to update both registers based on their previous values
    reg [9:0] sw_f = 10'd0, sw_s = 10'd0;  // Two switch synchronizer registers start with all bits low.
    always @(posedge clk)  // Sample switches on the rising edge of the system clock.
		begin  // Begin the two-stage switch update.
			sw_f <= SW;  // Capture the asynchronous switch inputs in the first stage.
			sw_s <= sw_f;  // Use the previous first-stage sample in the rest of the design.
		end  // End the switch synchronizer update.

	 // AI assitance: The following code for the Key 0 and 1 was generated with Claude
    wire k0_pulse, k1_pulse;  // One-clock pulses for KEY0 and KEY1.

    button_cond #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) b0  // Reuse the button conditioner for KEY0.
        (.clk(clk), .raw_n(KEY[0]), .pressed(), .pulse(k0_pulse));  // Use KEY0's rising press pulse. Leave its held-level output open.
    button_cond #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) b1  // Use a separate conditioner for KEY1.
        (.clk(clk), .raw_n(KEY[1]), .pressed(), .pulse(k1_pulse));  // Connect KEY1 and use its pulse output.

    wire key_ok = (sw_s[9:7] == 3'b101);  // SW9 and SW7 up with SW8 down form the admin key.

    // factory reset: all 10 switches up (1) and press KEY1
    wire sys_rst = k1_pulse && (sw_s == 10'h3FF);  // Recognize a reset only on a KEY1 press with all switches up.

    // State coding for the two FSMs
    localparam [2:0] A_LOCKED=3'd0, A_NAME=3'd1, A_PRICE=3'd2, A_STOCK=3'd3, A_FREE=3'd4;  // Admin state encodings.
    localparam [2:0] P_IDLE=3'd0, P_ACCUM=3'd1, P_VEND=3'd2, P_CHANGE=3'd3,  // Payment states for waiting, accumulating, vending, and returning.
                     P_SOLDOUT=3'd4, P_CHANGE_HOLD=3'd5;  // Sold-out state and the second half of the return interval.

    reg [2:0] astate = A_LOCKED, anext;  // Current and next admin state. Start locked.
    reg [2:0] pstate = P_SOLDOUT, pnext;  // Current and next payment state. Start sold out with no stock.

    wire admin_active = (astate != A_LOCKED);  // Any unlocked admin state enables the admin controls.
    wire pay_idle = (pstate == P_IDLE) || (pstate == P_SOLDOUT);  // The machine can enter admin mode while idle or sold out.
    wire chg = (pstate == P_CHANGE) || (pstate == P_CHANGE_HOLD);  // Both payout states use the same return display and LEDs.

    // ADMIN FSM (Moore). The mode indicators derive from astate. Switch values feed the datapath and display.
    always @* begin  // Compute the next admin state whenever a driving signal changes.
        anext = astate;  // Hold the current state unless a transition is requested.
        // admin mode locked
		  if (!key_ok) anext = A_LOCKED;  // Removing the switch key locks the admin controls.
        // admin mode unlocked
		  else case (astate)  // With the key present, choose the transition by current state.
            A_LOCKED:  // Wait to unlock from the locked state.
					if (pay_idle)  // Enter admin only when there is no payment or payout in progress.
						anext = A_NAME;  // Start in the product name editor.
            A_NAME:  // While editing the name, watch for the navigation button.
					if (k1_pulse)  // A KEY1 pulse advances the admin menu one step.
						anext = A_PRICE;  // Open the price editor.
            A_PRICE:  // While editing the price, watch for KEY1.
					if (k1_pulse)  // Check for a fresh press of the navigation button.
						anext = A_STOCK;  // Open the stock editor.
            A_STOCK:  // While editing stock, watch for KEY1.
					if (k1_pulse)  // Check for a fresh press of the navigation button.
						anext = A_FREE;  // Open the free-vend test state.
            A_FREE:  // While in free-vend mode, watch for KEY1.
					if (k1_pulse)  // Check for a fresh press of the navigation button.
						anext = A_NAME;  // Wrap the menu back to the name editor.
            default: anext = A_LOCKED;  // Recover from an invalid state by locking the controls.
        endcase  // End the admin transition table.
    end  // End the combinational admin logic.
	 
    always @(posedge clk)  // Update the current admin state at each rising clock edge.
	 begin  // Begin the admin state register update.
		if (sys_rst)  // Give factory reset priority over menu navigation.
			astate <= A_LOCKED;  // Lock the admin controls on reset.
		else  // Use the computed next state during normal operation.
			astate <= anext;  // Store the next admin state.
    end  // End the clocked admin logic.


 	 // AI assitance: The following code for the datapath registers was generated with Claude
    // datapath registers
    reg [9:0] balance = 10'd0;  // Customer credit in whole cents.
    reg [9:0] price = 10'd0;  // Saved product price in whole cents.
    reg [9:0] change_amt = 10'd0;  // Latched payout amount in whole cents.
    reg [6:0] stock = 7'd0;  // Number of products in stock.
    reg [24:0] name = 25'd0;  // Five 5-bit letter slots for the saved product name.
    reg [26:0] timer = 27'd0;  // Count clock cycles spent in the current payment state.

    // Each denomination has one switch. Zero or multiple switches are invalid.
    localparam [4:0] COIN_5 = 5'b00001, COIN_10 = 5'b00010,  // One-hot switch patterns for a nickel and a dime.
                     COIN_25 = 5'b00100, COIN_100 = 5'b01000,  // One-hot switch patterns for a quarter and a loonie.
                     COIN_200 = 5'b10000;  // One-hot switch pattern for a toonie.
    wire [4:0] coin_select = sw_s[4:0];  // SW4 through SW0 select the coin denomination.
    wire coin_count_view = sw_s[7];  // SW7 opens the tally view in customer mode.

    // Require the denomination and mode switches to stay put while KEY0
    // debounces. Changing a switch during a press cannot insert another coin.
    localparam SELECT_COUNT_WIDTH = (DEBOUNCE_CYCLES > 1) ? $clog2(DEBOUNCE_CYCLES + 1) : 1;  // Size the stable-count register to reach DEBOUNCE_CYCLES.
    wire [7:0] coin_controls = {sw_s[9:7], coin_select};  // Monitor the admin or tally switches along with the coin switches.
    reg [7:0] last_coin_controls = 8'd0;  // Save the previous setting for comparison on the next clock.
    reg [SELECT_COUNT_WIDTH-1:0] stable_count = 0;  // Count consecutive clocks with a stable setting.
    wire coin_controls_stable = (coin_controls == last_coin_controls) &&  // Require this clock's controls to match the previous sample.
                                (stable_count == DEBOUNCE_CYCLES);  // Require the stable count to reach the debounce interval.

    always @(posedge clk) begin  // Update the switch stability check on rising clock edges.
        last_coin_controls <= coin_controls;  // Keep a copy of the current controls for the next comparison.
        if (sys_rst || (coin_controls != last_coin_controls))  // Restart the count after a reset or a change of controls.
            stable_count <= 0;  // Clear the consecutive stable sample count.
        else if (!coin_controls_stable)  // Keep counting until the required interval has elapsed.
            stable_count <= stable_count + 1'b1;  // Count one more clock of unchanged controls.
    end  // End the stability counter update. A complete count holds its value.

    reg [9:0] coin_val;  // Decoded denomination in whole cents.
    always @* begin  // Recompute the coin value whenever the switch selection changes.
        case (coin_select)  // Match the complete five-bit switch pattern.
            COIN_5:   coin_val = 10'd5;  // One nickel is 5 cents.
            COIN_10:  coin_val = 10'd10;  // One dime is 10 cents.
            COIN_25:  coin_val = 10'd25;  // One quarter is 25 cents.
            COIN_100: coin_val = 10'd100;  // One loonie is 100 cents.
            COIN_200: coin_val = 10'd200;  // One toonie is 200 cents.
            default:  coin_val = 10'd0;  // Zero or multiple coin switches produce an invalid value of zero.
        endcase  // End the coin switch lookup.
    end  // End the combinational coin decoder.
    wire coin_valid = (coin_val != 10'd0);  // A nonzero decoded amount identifies a valid denomination.

	/* Contains the following features: 
		1) Adding a coin to the balance
		2) Checking if enough money exists for the product
		3) Calculating the product's price
		4) Limited product stock
	*/ 
	// AI assitance: The following code for the coin decoder's wire logic, comparator, and calculations were generated with Claude
    wire [9:0] total   = balance + coin_val;  // Compute the credit the customer would have after this coin.
    wire       enough  = (total >= price);  // Check whether that credit covers the saved price.
    wire [9:0] preview_price = {1'b0, sw_s[6:0], 2'b00} + {3'b000, sw_s[6:0]};  // Multiply the switch value by 5 using 4x plus x.
    wire [6:0] stock_in = (sw_s[6:0] > 7'd99) ? 7'd99 : sw_s[6:0];  // Cap the admin stock entry at 99 to fit the two-digit display.
    wire [4:0] letter   = (sw_s[4:0] >= 5'd1 && sw_s[4:0] <= 5'd26) ? sw_s[4:0] : 5'd0;  // Accept letter numbers 1 through 26. Map other codes to a blank.

    // The return display and coin decoder share change_amt. Paying $2 on a $1.50 item leaves
    // 50 cents in change_amt. That value gives rEt0.50 and two quarters.
    wire [2:0] c_toon; wire [2:0] c_loon; wire [1:0] c_quar; wire [1:0] c_dime; wire [1:0] c_nick;  // Wires for the five counts that make up the payout.
    change_maker cm (.amount(change_amt), .toonies(c_toon), .loonies(c_loon), .quarters(c_quar),  // Split the payout into coin counts.
                     .dimes(c_dime), .nickels(c_nick));  // Connect the remaining dime and nickel counts.

    // PAYMENT FSM (Mealy): outputs depend on "pstate" plus inputs
    // AI assitance: The following code for the payment FSM's logic was generated with Claude
    wire coin_in = k0_pulse && !k1_pulse && !admin_active && !key_ok &&  // Require KEY0 with neither KEY1 nor an active or requested admin mode.
                   !coin_count_view && coin_controls_stable && coin_valid &&  // Allow payment only in regular customer view with a stable, valid coin.
                   (price != 10'd0);  // A zero price means customer payment is disabled.
    wire refund_in = k1_pulse && !sys_rst && !admin_active;  // Treat KEY1 as a refund request when it is outside admin and reset.
    wire admin_edit = k0_pulse && admin_active && key_ok;  // Allow an edit only while the admin key is still present.
    wire free_take = admin_edit && (astate == A_FREE);  // Interpret KEY0 in FREE as a request to dispense one item.
    wire stock_empty = (stock == 7'd0);  // Detect when the inventory register is zero.
    wire timer_done = (timer >= ACTION_CYCLES-1);  // Counting from zero makes the last cycle ACTION_CYCLES minus one.

    reg        dec_stock, bal_add, bal_clr, load_change, coin_acc;  // Mealy control flags for stock, balance, payout, and accepted coins.
    reg [9:0]  change_next;  // The payout amount to latch when load_change is asserted.

    // The default assignments cover every state so the combinational controls need no storage.
    always @* begin  // Compute the payment transitions and controls from state and inputs.
        pnext = pstate;  // Hold the current payment state by default.
        dec_stock = 1'b0; bal_add = 1'b0; bal_clr = 1'b0;  // Default to no stock decrement and no balance update.
        load_change = 1'b0; change_next = 10'd0; coin_acc = 1'b0;  // Default to no coin acceptance and no payout load.
        case (pstate)  // Choose behavior by current payment state.
            P_IDLE, P_ACCUM: begin  // Share the transaction logic between idle and partial payment.
                if (refund_in && (pstate == P_ACCUM)) begin  // Give an outstanding refund priority when KEY1 is pressed.
                    pnext = P_CHANGE; bal_clr = 1'b1;  // Enter payout and request that the customer balance be cleared.
                    load_change = 1'b1; change_next = balance;  // Save the full balance as the refund amount before clearing it.
                end else if (stock_empty) begin  // With no stock, reject new purchases.
                    pnext = P_SOLDOUT;  // Enter the sold-out state.
                end else if (coin_in) begin  // Handle a valid coin insertion when stock is available.
                    coin_acc = 1'b1;  // Count this coin once in the selected denomination's tally.
                    if (enough) begin  // Vend if the current credit plus this coin covers the price.
                        pnext = P_VEND; dec_stock = 1'b1; bal_clr = 1'b1;  // Enter vend, decrement stock once, and clear the credit.
                        load_change = 1'b1; change_next = total - price;  // Return the exact difference between the total and the price.
                    end else begin  // Keep accepting coins when the customer still owes money.
                        pnext = P_ACCUM; bal_add = 1'b1;  // Enter or stay in accumulation and request the new balance.
                    end  // End the price comparison.
                end else if (free_take && (pstate == P_IDLE)) begin  // Allow a free vend from the admin menu while payment is idle.
                    pnext = P_VEND; dec_stock = 1'b1;  // Dispense one item and remove it from stock.
                    load_change = 1'b1;  // Latch the default payout of zero for the free vend.
                end  // End the transaction decision.
            end  // End the idle and accumulating states.
            P_VEND: begin  // While vending, hold the dispense indication until the timer expires.
                if (timer_done) begin  // Decide what follows the vend interval.
                    if (change_amt != 10'd0)  // Check whether any change is owed.
                        pnext = P_CHANGE;  // Start the return for a positive change amount.
                    else  // Handle an exact payment or a free vend.
                        pnext = stock_empty ? P_SOLDOUT : P_IDLE;  // Go straight to sold out or idle when no change is due.
                end  // End the timed vend decision.
            end  // End the vend state.
            P_CHANGE: begin  // Show rEt and the amount for the first timed return interval.
                if (timer_done) pnext = P_CHANGE_HOLD;  // Continue the same return display in the second interval.
            end  // End the first return state.
            P_CHANGE_HOLD: begin  // Hold rEt and the same amount for the second timed interval.
                if (timer_done) pnext = stock_empty ? P_SOLDOUT : P_IDLE;  // Finish the return in sold out or idle, depending on remaining stock.
            end  // End the return hold state.
            P_SOLDOUT: begin  // Await a restock while sold out.
                if (!stock_empty) pnext = P_IDLE;  // Resume idle when stock is available again.
            end  // End the sold-out state.
            default: pnext = P_SOLDOUT;  // An invalid payment state falls back to sold out.
        endcase  // End the payment transition table.
    end  // End the combinational payment logic.

    always @(posedge clk) begin  // Store the payment state and update the datapath on each rising edge.
        if (sys_rst) begin  // Give factory reset priority over every transaction.
            pstate <= P_SOLDOUT; balance <= 10'd0; price <= 10'd0;  // Return to sold out and clear the credit and price.
            stock <= 7'd0; name <= 25'd0; change_amt <= 10'd0; timer <= 27'd0;  // Clear stock, product name, saved payout, and timer.
        end else begin  // Apply normal state and datapath updates when reset is inactive.
            pstate <= pnext;  // Latch the computed next payment state.
            timer  <= (pstate != pnext) ? 27'd0 : timer + 1'b1;  // Restart the timer on a state change. Otherwise count another cycle.

            if (bal_clr)      balance <= 10'd0;  // Clear the balance when a vend or refund consumes it.
            else if (bal_add) balance <= total;  // Save the running total after a partial payment.

            if (load_change)  change_amt <= change_next;  // Latch a new payout amount only when requested by the FSM.

            if (astate == A_STOCK && admin_edit) stock <= stock_in;  // In the stock editor, KEY0 sets the saved quantity.
            else if (dec_stock)                stock <= stock - 1'b1;  // Each paid or free vend subtracts exactly one item.

            if (astate == A_PRICE && admin_edit) price <= preview_price;  // In the price editor, KEY0 saves the preview price.
            if (astate == A_NAME && admin_edit) name  <= {name[19:0], letter};  // Shift the name left five bits and append the new letter.
        end  // End the normal datapath updates.
    end  // End the clocked payment logic.

    // Register the decoded change before applying it to the coin tallies.
    // The valid pulses separate the change decoder and tally paths at 50 MHz.
    reg chg_pending = 1'b0;  // Mark that a newly latched payout needs its coin counts captured.
    reg chg_commit = 1'b0;  // Raise one pulse to apply the captured counts to the tallies.
    reg [2:0] returned_toon, returned_loon;  // Registered toonie and loonie counts.
    reg [1:0] returned_quar, returned_dime, returned_nick;  // Registered quarter, dime, and nickel counts.
    always @(posedge clk) begin  // Advance the payout pipeline on rising clock edges.
        chg_pending <= !sys_rst && load_change;  // Schedule coin-count capture after recording the payout amount.
        chg_commit <= !sys_rst && chg_pending;  // Schedule tally subtraction after the counts have been captured.
        if (chg_pending)  // Capture counts only for a new payout.
            {returned_toon, returned_loon, returned_quar, returned_dime, returned_nick}  // Bundle the five registers into one assignment target.
                <= {c_toon, c_loon, c_quar, c_dime, c_nick};  // Latch the five decoded counts from change_maker.
    end  // End the payout pipeline update.

    // Add accepted coins and subtract the registered change exactly once.
    wire signed [7:0] n5, n10, n25, n100, n200;  // Signed net counts for the five denominations.
    // AI assitance: Asked Claude how to format the tally for the 5 cent and 1 dollar coins, then copied the structure for the other coins
	 coin_tally u_t5   (.clk(clk), .rst(sys_rst), .inc(coin_acc & (coin_select == COIN_5)),  // Count a newly accepted nickel.
                       .dec(chg_commit ? {1'b0, returned_nick} : 3'd0), .cnt(n5));  // Zero-extend and subtract the nickel payout on the commit pulse.
    coin_tally u_t10  (.clk(clk), .rst(sys_rst), .inc(coin_acc & (coin_select == COIN_10)),  // Count a newly accepted dime.
                       .dec(chg_commit ? {1'b0, returned_dime} : 3'd0), .cnt(n10));  // Zero-extend and subtract the dime payout on the commit pulse.
    coin_tally u_t25  (.clk(clk), .rst(sys_rst), .inc(coin_acc & (coin_select == COIN_25)),  // Count a newly accepted quarter.
                       .dec(chg_commit ? {1'b0, returned_quar} : 3'd0), .cnt(n25));  // Zero-extend and subtract the quarter payout on the commit pulse.
    coin_tally u_t100 (.clk(clk), .rst(sys_rst), .inc(coin_acc & (coin_select == COIN_100)),  // Count a newly accepted loonie.
                       .dec(chg_commit ? returned_loon : 3'd0), .cnt(n100));  // Subtract returned loonies once and expose the running loonie count.
    coin_tally u_t200 (.clk(clk), .rst(sys_rst), .inc(coin_acc & (coin_select == COIN_200)),  // Count a newly accepted toonie.
                       .dec(chg_commit ? returned_toon : 3'd0), .cnt(n200));  // Subtract returned toonies once and expose the running toonie count.

    // Selected tally for the coin-count view
    reg signed [7:0] tsel;  // The signed net count selected for the display.
    always @* begin  // Recompute the selected tally when a coin switch or count changes.
        case (coin_select)  // Use the same denomination switches as the payment decoder.
            COIN_5: tsel = n5;  // Select the nickel count.
            COIN_10: tsel = n10;  // Select the dime count.
            COIN_25: tsel = n25;  // Select the quarter count.
            COIN_100: tsel = n100;  // Select the loonie count.
            COIN_200: tsel = n200;  // Select the toonie count.
            default:  tsel = 8'sd0;  // Use zero internally when no single denomination matches.
        endcase  // End the tally selection table.
    end  // End the combinational tally selection.
	 
	 // AI assitance: The following code for the coin-count view and number conversion logic were generated with Claude
	 wire       tneg = tsel[7];  // The high bit is the sign of this two's-complement count.
    wire [7:0] tmag = tneg ? (~tsel + 8'd1) : tsel;  // For a negative count, invert and add one to get its magnitude.
    wire [3:0] tm_h, tm_t, tm_o;  // Hold the magnitude's hundreds, tens, and ones as BCD digits.
    bin2bcd10 u_tm (.bin({2'b00, tmag}), .hundreds(tm_h), .tens(tm_t), .ones(tm_o));  // Pad the magnitude to 10 bits and convert it to decimal digits.

    // bal is balance, pr is saved price, pp is preview price, st is saved stock, and ps is preview stock.
	 wire [3:0] bal_h, bal_t, bal_o, pr_h, pr_t, pr_o, pp_h, pp_t, pp_o;  // Decimal digits for balance, saved price, and preview price.
    wire [3:0] st_h, st_t, st_o, ps_h, ps_t, ps_o;  // Decimal digits for saved stock and preview stock.
    bin2bcd10 u_bal (.bin(balance), .hundreds(bal_h), .tens(bal_t), .ones(bal_o));  // Convert the customer balance in cents.
    bin2bcd10 u_pr (.bin(price), .hundreds(pr_h), .tens(pr_t), .ones(pr_o));  // Convert the saved price in cents.
    bin2bcd10 u_pp (.bin(preview_price), .hundreds(pp_h), .tens(pp_t), .ones(pp_o));  // Convert the price currently selected on the switches.
    // AI assitance: Claude suggested to add three leading zeros as 10-bit is expected but we currently have 7 bit from stock
	 bin2bcd10 u_st (.bin({3'b000, stock}), .hundreds(st_h), .tens(st_t), .ones(st_o));  // Pad the saved stock to 10 bits and convert it.
    bin2bcd10 u_ps (.bin({3'b000, stock_in}), .hundreds(ps_h), .tens(ps_t), .ones(ps_o));  // Convert the stock selected by the admin to decimal digits.

    wire [3:0] coin_h, coin_t, coin_o;  // Hold the three decimal digits of the selected coin value.
    bin2bcd10 u_coin (.bin(coin_val), .hundreds(coin_h), .tens(coin_t), .ones(coin_o));  // Convert the selected denomination from binary cents.
    wire [17:0] coin_digits = num3(coin_h, coin_t, coin_o);  // Pack the three coin-value glyphs with leading spaces as needed.

    wire [3:0] change_dollars, change_tens, change_ones;  // A dollars digit and two cents digits fit after the rEt prefix.
    bin2bcd10 u_change (.bin(change_amt), .hundreds(change_dollars),  // Convert the latched payout. Its hundreds-of-cents digit is dollars.
                        .tens(change_tens), .ones(change_ones));  // Use the tens and ones of cents to the right of the decimal point.

    // The first matching display branch wins. HEX5 is the leftmost position.
    // display multiplexer (with the actual information displayed on the board)
    // AI assitance: The following code for showcasing the 7-segment displays sections was generated with Claude
    wire [1:0] user_view = sw_s[6:5];  // Take the customer's view code from SW6 and SW5.
    wire [1:0] display_view = (user_view == 2'b00 && pstate == P_ACCUM) ? 2'b10 : user_view;  // Default to BAL during partial payment.
    wire show_return_amount = !admin_active && chg;  // Use the rEt display in customer mode throughout both payout states.
    reg [5:0] g5, g4, g3, g2, g1, g0;  // One glyph code per display, ordered from HEX5 on the left to HEX0.
    always @* begin  // Recompute all six glyphs when any display input changes.
        {g5,g4,g3,g2,g1,g0} = {6{G_BL}};  // Default every position to blank so unused digits are cleared.
        if (admin_active) begin  // Give the admin display first priority.
            case (astate)  // Select the admin screen using the current admin state.
                A_NAME: begin  // Show the letter editor.
                    g5 = nameg(letter);  // Preview the letter under the switches on the far left.
                    g4 = nameg(name[24:20]); g3 = nameg(name[19:15]);  // Show the oldest two saved letter slots.
                    g2 = nameg(name[14:10]); g1 = nameg(name[9:5]);  // Show the next two saved letter slots.
                    g0 = nameg(name[4:0]);  // Show the newest saved letter at the right edge.
                end  // End the name display.
                A_PRICE: begin  // Show the price editor.
                    {g5,g4,g3} = num3(pp_h, pp_t, pp_o);  // Place the preview price in cents on the left.
                    {g2,g1,g0} = num3(pr_h, pr_t, pr_o);  // Place the saved price in cents on the right.
                end  // End the price display.
                A_STOCK: begin  // Show the stock editor.
                    {g5,g4} = num2(ps_t, ps_o);  // Place the preview quantity on the left.
                    {g1,g0} = num2(st_t, st_o);  // Place the saved quantity on the right.
                end  // End the stock display.
                default: begin  // The remaining active mode is FREE.
                    g5 = G_F; g4 = G_R; g3 = G_E; g2 = G_E;  // Spell FREE across the four left positions.
                    {g1,g0} = num2(st_t, st_o);  // Show the current inventory on the right.
                end  // End the free-vend display.
            endcase  // End the admin screen selection.
        end else if (show_return_amount) begin  // Show a payout before considering any customer view switches.
            // Keep "rEt" and the amount visible for both timed change states.
            g5 = G_R; g4 = G_E; g3 = G_T;  // Spell rEt on HEX5, HEX4, and HEX3.
            g2 = {2'b10, change_dollars};  // Build the digit code for the dollars position.
            g1 = {2'b10, change_tens};  // Build the tens-of-cents digit, including a zero if needed.
            g0 = {2'b10, change_ones};  // Build the ones-of-cents digit, including a zero if needed.
        end else if (pstate == P_VEND) begin  // Show confirmation while the machine dispenses an item.
            g4 = G_E; g3 = G_N; g2 = G_J; g1 = G_O; g0 = G_Y;  // Spell ENJOY on five displays and leave HEX5 blank.
        end else if (coin_count_view) begin  // Show net coin counts when the tally view is selected.
            if (coin_valid) begin  // Require a valid denomination to show its count.
                {g5,g4,g3} = coin_digits;  // Put the selected coin's value in cents on the left.
                if (tneg && tmag < 8'd10) begin  // A one-digit negative count needs the minus sign on HEX1.
                    g1 = G_DASH; g0 = {2'b10, tm_o};  // Put the minus sign just to the left of the ones digit.
                end else if (tneg) begin  // A two-digit negative count needs the minus sign on HEX2.
                    g2 = G_DASH; g1 = {2'b10, tm_t}; g0 = {2'b10, tm_o};  // Show the minus sign followed by both digits of the magnitude.
                end else  // Use normal two-digit formatting for a nonnegative count.
                    {g1,g0} = num2(tm_t, tm_o);  // Show the count on the right and blank any leading zero.
            end else begin  // With no single coin selected, prompt the user to choose one.
                g4 = G_C; g3 = G_O; g2 = G_I; g1 = G_N;  // Spell COIN across the center four positions.
            end  // End the coin tally display.
        end else if (coin_valid && (user_view == 2'b00 || user_view == 2'b11)) begin  // In default or quantity view, prioritize a valid coin preview.
            // Show the coin before insertion alongside the remaining item count.
            {g5,g4,g3} = coin_digits;  // Show the coin value on HEX5 through HEX3.
            g2 = G_Q;  // Put a Q before the stock quantity.
            {g1,g0} = num2(st_t, st_o);  // Show up to two digits of stock on the right.
        end else begin  // Handle the regular views when there is no higher-priority display.
            case (display_view)  // Use the effective view, including the partial-payment fallback.
                2'b00: begin  // The default view shows the item name or EMPTY.
                    if (pstate == P_SOLDOUT) begin  // Choose the empty-stock message when sold out.
                        g4 = G_E; g3 = G_M; g2 = G_P; g1 = G_T; g0 = G_Y;  // Spell EMPTY across five displays.
                    end else begin  // When ready, show the saved product name.
                        g4 = nameg(name[24:20]); g3 = nameg(name[19:15]);  // Convert the oldest two saved letters.
                        g2 = nameg(name[14:10]); g1 = nameg(name[9:5]);  // Convert the next two saved letters.
                        g0 = nameg(name[4:0]);  // Convert the newest saved letter.
                    end  // End the choice between EMPTY and the product name.
                end  // End the default view.
                2'b01: begin  // The price view uses switch code 01.
                    g5 = G_P; g4 = G_R; g3 = G_I;  // Spell PRI on the left.
                    {g2,g1,g0} = num3(pr_h, pr_t, pr_o);  // Show the saved price in whole cents on the right.
                end  // End the price view.
                2'b10: begin  // The balance view uses switch code 10.
                    g5 = G_B; g4 = G_A; g3 = G_L;  // Spell BAL on the left.
                    {g2,g1,g0} = num3(bal_h, bal_t, bal_o);  // Show the current customer credit in cents on the right.
                end  // End the balance view.
                default: begin  // The remaining view code, 11, selects stock quantity.
                    g5 = G_Q; g4 = G_T; g3 = G_Y;  // Spell QTY on the left.
                    {g1,g0} = num2(st_t, st_o);  // Show the stock quantity on the two rightmost displays.
                end  // End the stock view.
            endcase  // End the regular customer view table.
        end  // End the display priority chain.
    end  // End the combinational glyph selection.

    seg7 d5 (.g(g5), .hex(HEX5));  // Decode the leftmost display glyph.
    seg7 d4 (.g(g4), .hex(HEX4));  // Decode the second display glyph.
    seg7 d3 (.g(g3), .hex(HEX3));  // Decode the third display glyph.
    wire [7:0] hex2_segments;  // Keep the HEX2 decoder output separate so we can control its dot.
    seg7 d2 (.g(g2), .hex(hex2_segments));  // Decode the fourth glyph, which holds the payout dollars digit.
    assign HEX2 = {~show_return_amount, hex2_segments[6:0]};  // Drive the dot low during a return. Keep the seven segment bits.
    seg7 d1 (.g(g1), .hex(HEX1));  // Decode the second-from-right display glyph.
    seg7 d0 (.g(g0), .hex(HEX0));  // Decode the rightmost display glyph.

	 // LED displays 
    assign LEDR[0] = (pstate == P_VEND);  // LED0 indicates that one item is being dispensed.
    assign LEDR[1] = chg;  // LED1 indicates that a refund or change payout is in progress.
    assign LEDR[2] = (pstate == P_SOLDOUT);  // LED2 indicates the sold-out state.
    assign LEDR[3] = key_ok;  // LED3 indicates the admin switch key is present.
    assign LEDR[4] = admin_active;  // LED4 indicates the admin menu is active.
    assign LEDR[5] = chg ? (c_nick != 2'd0): (astate == A_NAME);  // LED5 shows a nickel return or the NAME state.
    assign LEDR[6] = chg ? (c_dime != 2'd0): (astate == A_PRICE);  // LED6 shows a dime return or the PRICE state.
    assign LEDR[7] = chg ? (c_quar != 2'd0): (astate == A_STOCK);  // LED7 shows a quarter return or the STOCK state.
    assign LEDR[8] = chg ? (c_loon != 3'd0): (astate == A_FREE);  // LED8 shows a loonie return or the FREE state.
    assign LEDR[9] = chg ? (c_toon != 3'd0): (pstate == P_ACCUM);  // LED9 shows a toonie return or that partial payment is stored.
endmodule  // End the DE10-Lite vending machine module.
