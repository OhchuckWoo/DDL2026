`include "uvm_macros.svh"
package soc_uvm_pkg;
    import uvm_pkg::*;
    localparam int N_IMG_DATA = 64;
    bit [7:0] g_frames [N_IMG_DATA * 128];
    int       g_labels [N_IMG_DATA];
    `include "agents/cam_agent.sv"
    `include "agents/gpio_agent.sv"
    `include "agents/bus_monitor.sv"
    `include "agents/cc_monitor.sv"
    `include "agents/host_monitor.sv"
    `include "env/soc_ref_model.sv"
    `include "env/soc_scoreboard.sv"
    `include "env/soc_coverage.sv"
    `include "env/soc_env.sv"
    `include "seq/soc_seq_lib.sv"
    `include "tests/soc_test_lib.sv"
    `include "tests/soc_timeout_test.sv"
    `include "tests/soc_post_test.sv"
endpackage
