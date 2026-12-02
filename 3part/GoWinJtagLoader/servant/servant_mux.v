/*
 mem = 00
 gpio = 01 (with_compdec=1 splits 010/011)
 timer = 10
 testcon = 11
 */
module servant_mux
  (
   input wire 	      i_clk,
   input wire 	      i_rst,
   input wire [31:0]  i_wb_cpu_adr,
   input wire [31:0]  i_wb_cpu_dat,
   input wire [31:0]  i_wb_debug_dat,
   input wire [3:0]   i_wb_cpu_sel,
   input wire 	      i_wb_cpu_we,
   input wire 	      i_wb_cpu_cyc,
   output wire [31:0] o_wb_cpu_rdt,
   output reg 	      o_wb_cpu_ack,

   output wire 	      o_wb_gpio_dat,
   output wire 	      o_wb_gpio_we,
   output wire 	      o_wb_gpio_cyc,
   input wire 	      i_wb_gpio_rdt,

   output wire [31:0] o_wb_timer_dat,
   output wire 	      o_wb_timer_we,
   output wire 	      o_wb_timer_cyc,
   input wire [31:0]  i_wb_timer_rdt,
   output wire [31:0] o_wb_compdec_adr,
   output wire [31:0] o_wb_compdec_dat,
   output wire [3:0]  o_wb_compdec_sel,
   output wire        o_wb_compdec_we,
   output wire        o_wb_compdec_cyc,
   input wire [31:0]  i_wb_compdec_rdt,
   input wire         i_wb_compdec_ack);

   parameter sim = 0;
   parameter with_compdec = 0;

   wire [1:0] 	  s = i_wb_cpu_adr[31:30];
   wire gpio_sel = (s == 2'b01) && (!with_compdec || !i_wb_cpu_adr[29]);
   wire compdec_sel = with_compdec && (s == 2'b01) && i_wb_cpu_adr[29];
   reg regular_ack;

   assign o_wb_cpu_rdt = compdec_sel ? i_wb_compdec_rdt :
                         (s == 2'b10) ? i_wb_timer_rdt :
                         (s == 2'b11) ? i_wb_debug_dat :
                         {31'd0,i_wb_gpio_rdt};

   always @(posedge i_clk) begin
      regular_ack <= 1'b0;
      if (i_wb_cpu_cyc & !regular_ack)
        regular_ack <= 1'b1;
      if (i_rst)
        regular_ack <= 1'b0;
   end

   always @* o_wb_cpu_ack = compdec_sel ? i_wb_compdec_ack : regular_ack;

   assign o_wb_gpio_dat = i_wb_cpu_dat[0];
   assign o_wb_gpio_we  = i_wb_cpu_we;
   assign o_wb_gpio_cyc = i_wb_cpu_cyc & gpio_sel;

   assign o_wb_timer_dat = i_wb_cpu_dat;
   assign o_wb_timer_we  = i_wb_cpu_we;
   assign o_wb_timer_cyc = i_wb_cpu_cyc & (s == 2'b10);

   assign o_wb_compdec_adr = i_wb_cpu_adr;
   assign o_wb_compdec_dat = i_wb_cpu_dat;
   assign o_wb_compdec_sel = i_wb_cpu_sel;
   assign o_wb_compdec_we  = i_wb_cpu_we;
   assign o_wb_compdec_cyc = i_wb_cpu_cyc & compdec_sel;

endmodule
