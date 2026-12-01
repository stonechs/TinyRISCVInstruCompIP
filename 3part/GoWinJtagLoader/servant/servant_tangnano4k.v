`default_nettype none
// Servant SoC on the Sipeed Tang Nano 4K (GW1NSR-LV4CQN48PC6/I5).
// The board target uses the 27 MHz oscillator and a 27 MHz PLL clock,
// on-chip RAM and one LED.
module servant_tangnano4k
  #(parameter memfile = "blinky.hex",
    parameter memsize = 8192)
   (input wire  i_clk,    // pin 45, 27 MHz
    input wire  i_rst_n,  // pin 15, system reset, active low
    output wire o_led);   // pin 10, active low

   wire q;
   wire sys_clk;
   wire pll_lock;

   // 27 MHz input -> 27 MHz system clock. With IDIV=2, FBDIV=2 and ODIV=32,
   // the PLL VCO runs at 864 MHz, within the PLLVR range accepted by Gowin.
   PLLVR #(
      .FCLKIN("27.0"),
      .IDIV_SEL(1),
      .FBDIV_SEL(1),
      .ODIV_SEL(32),
      .DYN_IDIV_SEL("false"),
      .DYN_FBDIV_SEL("false"),
      .DYN_ODIV_SEL("false"),
      .DEVICE("GW1NSR-4C")
   ) pll_inst (
      .CLKIN(i_clk),
      .CLKOUT(sys_clk),
      .LOCK(pll_lock),
      .CLKFB(1'b0),
      .FBDSEL(6'b0),
      .IDSEL(6'b0),
      .ODSEL(6'b0),
      .DUTYDA(4'b0),
      .PSDA(4'b0),
      .FDLY(4'b0),
      .RESET(1'b0),
      .RESET_P(1'b0),
      .VREN(1'b1),
      .CLKOUTP(),
      .CLKOUTD(),
      .CLKOUTD3()
   );

   // Synchronize the external reset and keep the SoC in reset briefly after
   // release so its RAM and SERV register file settle before instruction fetch.
   reg [1:0] rst_n_sync = 2'b00;
   reg [5:0] rst_cnt    = 6'd0;

   always @(posedge sys_clk) begin
      rst_n_sync <= {rst_n_sync[0], i_rst_n & pll_lock};

      if (!rst_n_sync[1])
        rst_cnt <= 6'd0;
      else if (!rst_cnt[5])
        rst_cnt <= rst_cnt + 6'd1;
   end

   servant
     #(.memfile (memfile),
       .memsize (memsize))
   servant
     (.wb_clk (sys_clk),
      .wb_rst (!rst_cnt[5]),
      .q      (q));

   // The Tang Nano 4K user LED is active low.
   assign o_led = ~q;

endmodule
`default_nettype wire
