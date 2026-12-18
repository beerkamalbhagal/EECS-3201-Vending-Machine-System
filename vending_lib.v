//==============================================================
// AI assitance: The following file summary was generated with Claude
// vending_lib.v  -  helper modules for the DE10-Lite vending machine
//
//   button_cond : synchronizer + debouncer + one-clock press pulse
//   raw_n   : raw active-low push button (KEY)
//   pressed : debounced level (1 = held down)
//   pulse   : single clock pulse on each debounced press
//
//   seg7 : glyph code -> active-low 7-segment pattern (DE10-Lite)
//   Letters follow the Siekoo 7-segment alphabet (fakoo.de/en/siekoo.html)
//   0..25  = A..Z      32..41 = digits 0..9      42 = dash      others = blank
//==============================================================

module button_cond #(  // Condition one mechanical push button for the transaction logic.
    parameter DEBOUNCE_CYCLES = 500_000  // Default debounce interval is 10 ms at 50 MHz.
)(  // Start the button conditioner ports.
    input  clk,  // System clock for the synchronizer and debounce counter.
    input  raw_n,  // Raw pin reads 0 while the button is pressed.
    output reg pressed = 1'b0,  // Filtered button level starts released, which is 0 internally.
    output pulse  // One-clock event for each new debounced press.
);  // End the button conditioner ports.
	 // s0 = first sync stage, s1 = second sync stage
	 // prev = previous pressed state, cnt = count clock cycles when debouncing
    reg s0 = 1'b0, s1 = 1'b0;  // Two flip-flops synchronize the asynchronous button signal.
    reg prev = 1'b0;  // Keep the previous filtered value for edge detection.
    reg [23:0] cnt = 24'd0;  // Count consecutive samples that disagree with the filtered value.

    always @(posedge clk) begin  // Sample the button and update the debounce logic on a rising edge.
        // button release = 1, button press = 0
		  // since ~raw_n reverses the signal, now button release = 0, button press = 1 
		  s0   <= ~raw_n;  // Invert the active-low input as the first stage samples it.
        s1   <= s0;  // Capture the first stage's old value to reduce metastability risk.
        prev <= pressed;  // Remember the old debounced level before this clock's update.
        
		  if (s1 == pressed)  // If the synchronized button matches the filtered state, no change is pending.
            cnt <= 24'd0;  // Clear the count if the signal settles back to its old state.
        else if (cnt == DEBOUNCE_CYCLES-1) begin  // Accept the transition after the full debounce interval.
            pressed <= s1;  // Store the new debounced level, whether pressed or released.
            cnt     <= 24'd0;  // Clear the counter after accepting the transition.
        end else  // The signal still differs from the old state and needs more time.
            cnt <= cnt + 1'b1;  // Count one more clock with the new button level.
    end  // End the clocked button update.

	 // The press edge is the first clock with pressed high and prev still low.
    assign pulse = pressed & ~prev;  // Pulse when pressed is 1 and the previous filtered sample was 0.
endmodule  // End the button conditioner.

// AI assitance: The following code for the seg7 decoder was generated with Claude
module seg7 (  // Decode a glyph to the electrical values for one HEX display.
    input      [5:0] g,  // Six-bit glyph index for a letter, digit, dash, or blank.
    output     [7:0] hex  // Bit 7 is the dot. Bits 6:0 are g through a. A 0 lights a segment.
);  // End the display decoder ports.
    reg [6:0] s;  // Build the pattern in active-high form so each 1 names a lit segment.
    always @* begin  // Recompute the segment pattern whenever the glyph changes.
        case (g)  // Look up the active-high segment mask by glyph code.
            6'd0 : s = 7'h5F;  // A  (abcdeg)
            6'd1 : s = 7'h7C;  // B  (cdefg)
            6'd2 : s = 7'h58;  // C  (deg)
            6'd3 : s = 7'h5E;  // D  (bcdeg)
            6'd4 : s = 7'h79;  // E  (adefg)
            6'd5 : s = 7'h71;  // F  (aefg)
            6'd6 : s = 7'h3D;  // G  (acdef)
            6'd7 : s = 7'h74;  // H  (cefg)
            6'd8 : s = 7'h11;  // I  (ae)
            6'd9 : s = 7'h0D;  // J  (acd)
            6'd10: s = 7'h75;  // K  (acefg)
            6'd11: s = 7'h38;  // L  (def)
            6'd12: s = 7'h55;  // M  (aceg)
            6'd13: s = 7'h54;  // N  (ceg)
            6'd14: s = 7'h5C;  // O  (cdeg)
            6'd15: s = 7'h73;  // P  (abefg)
            6'd16: s = 7'h67;  // Q  (abcfg)
            6'd17: s = 7'h50;  // R is drawn as a lowercase r using segments e and g.
            6'd18: s = 7'h2D;  // S  (acdf)
            6'd19: s = 7'h78;  // T is drawn as a lowercase t using segments d, e, f, and g.
            6'd20: s = 7'h1C;  // U  (cde)
            6'd21: s = 7'h2A;  // V  (bdf)
            6'd22: s = 7'h6A;  // W  (bdfg)
            6'd23: s = 7'h14;  // X  (ce)
            6'd24: s = 7'h6E;  // Y  (bcdfg)
            6'd25: s = 7'h1B;  // Z  (abde)
            6'd32: s = 7'h3F;  // 0
            6'd33: s = 7'h06;  // 1
            6'd34: s = 7'h5B;  // 2
            6'd35: s = 7'h4F;  // 3
            6'd36: s = 7'h66;  // 4
            6'd37: s = 7'h6D;  // 5
            6'd38: s = 7'h7D;  // 6
            6'd39: s = 7'h07;  // 7
            6'd40: s = 7'h7F;  // 8
            6'd41: s = 7'h6F;  // 9
            6'd42: s = 7'h40;  // - (g)
            default: s = 7'h00; // blank
        endcase  // End the glyph lookup.
    end  // End the combinational segment selection.
    assign hex = {1'b1, ~s};  // Keep the dot off by default and invert the seven bits for active-low hardware.
endmodule  // End the single-display decoder.

// Binary-coded decimal (BCD) uses four bits per decimal digit. This module keeps the lowest three digits.
module bin2bcd10 (  // Convert binary to three BCD digits, one 4-bit value per decimal digit.
    input [9:0] bin,  // The unsigned 10-bit value to convert.
    output reg [3:0] hundreds,  // Most significant decimal digit among the three outputs.
    output reg [3:0] tens,  // Middle decimal digit.
    output reg [3:0] ones  // Least significant decimal digit.
);  // End the binary-to-BCD converter ports.
    integer i;  // Loop index for the ten input bits.
    // A 22 bit register (10 bits from the binary + 4 bits each for ones, tens, and hundreds)
	 reg [21:0] sh;  // Scratch register holding the BCD digits above the binary input.
    always @* begin  // Recompute the conversion whenever the binary input changes.
        sh = 22'd0;  // Clear all BCD digits and scratch bits before starting.
        sh[9:0] = bin;  // Place the binary input in the ten low bits.
        
        // AI assitance: Asked Claude to format the extraction of ones, tens, and hundreds place through a for loop
		  // Double dabble shifts one input bit at a time. A digit of 5 or more needs a decimal carry
		  // when doubled. Adding 3 before the shift puts that carry in the next four-bit digit.
		  for (i = 0; i < 10; i = i + 1) begin  // Shift one binary bit into the decimal digits each pass.
            if (sh[21:18] >= 4'd5) sh[21:18] = sh[21:18] + 4'd3;  // Add 3 before shifting if the hundreds digit is 5 or more.
            if (sh[17:14] >= 4'd5) sh[17:14] = sh[17:14] + 4'd3;  // Apply the same decimal carry correction to the tens digit.
            if (sh[13:10] >= 4'd5) sh[13:10] = sh[13:10] + 4'd3;  // Apply the same decimal carry correction to the ones digit.
            sh = sh << 1;  // Shift left to move the next binary bit into the ones digit.
        end  // End one double-dabble iteration.
        hundreds = sh[21:18];  // Read the finished hundreds digit.
        tens     = sh[17:14];  // Read the finished tens digit.
        ones     = sh[13:10];  // Read the finished ones digit.
    end  // End the combinational conversion.
endmodule  // End the binary-to-BCD converter.

// Greedy change, from the largest denomination to the smallest.
module change_maker (  // Break the total return in cents into Canadian coins.
    input  [9:0] amount,  // Latched payout amount. The machine supplies multiples of 5 cents.
    output [2:0] toonies,  // Number of 200-cent coins to return.
    output [2:0] loonies,  // Number of 100-cent coins to return.
    output [1:0] quarters,  // Number of 25-cent coins to return.
    output [1:0] dimes,  // Number of 10-cent coins to return.
    output [1:0] nickels  // Number of 5-cent coins to return.
);  // End the change maker ports.
    // Get both dollar denominations from the same whole-dollar quotient.
    // The 10-bit input can represent at most 10 whole dollars.
    wire [9:0] dollars = amount / 10'd100;  // Divide by 100 and keep the integer number of dollars.
    wire [9:0] dollar_remainder = amount % 10'd100;  // Take the remainder to get the cents left after whole dollars.
    wire [6:0] cents = dollar_remainder[6:0];  // Seven bits are enough for a remainder from 0 through 99.
    assign toonies = dollars[3:1];  // Divide the whole dollars by two by dropping bit 0.
    assign loonies = {2'b00, dollars[0]};  // An odd number of whole dollars leaves one loonie after the toonies.

    // The remainder is under 100 cents, so compare against the three
    // possible positive quarter totals and subtract the one selected.
    reg [1:0] quarter_count;  // Temporary count from the quarter-selection logic.
    reg [6:0] after_quarters;  // Cents remaining after taking out quarters.
    always @* begin  // Recompute the quarter count and remainder when the cents change.
        if (cents >= 7'd75) begin  // Check the largest possible quarter total first.
            quarter_count = 2'd3;  // Take three quarters for 75 through 99 cents.
            after_quarters = cents - 7'd75;  // Remove 75 cents from the amount left.
        end else if (cents >= 7'd50) begin  // Check for at least 50 cents after ruling out three quarters.
            quarter_count = 2'd2;  // Take two quarters for 50 through 74 cents.
            after_quarters = cents - 7'd50;  // Remove 50 cents from the amount left.
        end else if (cents >= 7'd25) begin  // Check for at least 25 cents after ruling out two quarters.
            quarter_count = 2'd1;  // Take one quarter for 25 through 49 cents.
            after_quarters = cents - 7'd25;  // Remove 25 cents from the amount left.
        end else begin  // Fewer than 25 cents cannot pay for a quarter.
            quarter_count = 2'd0;  // Return zero quarters.
            after_quarters = cents;  // Pass all of the cents to the dime and nickel calculation.
        end  // End the quarter calculation.
    end  // End the combinational quarter logic.
    assign quarters = quarter_count;  // Expose the selected quarter count at the output.
    assign dimes = (after_quarters >= 7'd20) ? 2'd2 :  // The remainder is below 25 cents, so two dimes is the maximum.
                   (after_quarters >= 7'd10) ? 2'd1 : 2'd0;  // With fewer than 20 cents, return one dime if at least 10 remain.
    assign nickels = ((after_quarters >= 7'd5 && after_quarters < 7'd10) ||  // With no dime, a remainder of 5 through 9 needs one nickel.
                      (after_quarters >= 7'd15 && after_quarters < 7'd20)) ? 2'd1 : 2'd0;  // With one dime, 15 through 19 also leaves at least 5 cents.
endmodule  // End the change maker.

// The design assumes an unlimited change float. Negative counts track net coins returned.
// +1 for each coin inserted, -n for some coins given back as change.
// Counter is limited to a range of -99 to +99
module coin_tally (  // Maintain the signed net count for one denomination.
    input  clk,  // System clock for the tally register.
    input  rst,  // Factory reset clears the tally on a rising edge.
    input  inc,  // Add one when an insertion of this denomination is accepted.
    input  [2:0] dec,  // Subtract this many coins when a payout is committed.
    output reg signed [7:0] cnt = 8'sd0  // Store the net count as a signed 8-bit value, starting at zero.
);  // End the coin tally ports.
    // Pad inc and dec with zeros before signing them so each is a positive coin count.
    wire signed [8:0] nxt = cnt + $signed({8'b0, inc}) - $signed({6'b0, dec});  // Add insertions and subtract payouts with signed arithmetic.
    always @(posedge clk)  // Update the saved count on each rising edge.
		begin  // Begin the tally register update.
			if (rst)  // Give factory reset first priority.
				cnt <= 8'sd0;  // Set the tally to zero when a factory reset occurs.
			else if (nxt > 99)  // Check for a value above the two-digit limit.
				cnt <= 8'sd99;  // Clamp the positive count to 99.
			else if (nxt < -99)  // Check for a value below the negative two-digit limit.
				cnt <= -8'sd99;  // Clamp the negative count to minus 99.
			else  // An in-range result fits in the signed output.
				cnt <= nxt[7:0];  // Save the low eight bits as the new signed count.
    end  // End the clocked tally update.
endmodule  // End the coin tally module.
