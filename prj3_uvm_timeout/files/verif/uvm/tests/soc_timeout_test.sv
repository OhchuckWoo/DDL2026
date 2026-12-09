class soc_timeout_sb extends soc_scoreboard;
    `uvm_component_utils(soc_timeout_sb)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void report_phase(uvm_phase phase);
        `uvm_info("SB", $sformatf("camera frames %0d, accepted %0d, outputs %0d (expected 0: every frame times out)",
                                  n_cam, n_acc, n_out), UVM_NONE)
        if (n_out != 0) `uvm_error("SB", $sformatf("%0d GPIO outputs, expected none", n_out))
    endfunction
endclass

class soc_timeout_checker extends uvm_component;
    `uvm_component_utils(soc_timeout_checker)
    uvm_analysis_imp #(cc_run_item, soc_timeout_checker) imp;
    int n_run = 0, n_timeout = 0;
    int max_clear = 2000;           
    function new(string name, uvm_component parent); super.new(name, parent); imp = new("imp", this); endfunction
    function void write(cc_run_item t);
        n_run++;
        `uvm_info("TO", t.convert2string(), UVM_LOW)
        if (!t.timeout) begin
            `uvm_error("TO", $sformatf("RUN ended without TIMEOUT (hang firmware never finishes): %s", t.convert2string()))
            return;
        end
        n_timeout++;
        if (t.len != soc_pkg::CC_TIMEOUT)
            `uvm_error("TO", $sformatf("RUN lasted %0d clocks, expected CC_TIMEOUT = %0d", t.len, soc_pkg::CC_TIMEOUT))
        if (!t.evt)
            `uvm_error("TO", "no CLUSTER event in the clock TIMEOUT was set")
        if (t.clear_lat > max_clear)
            `uvm_error("TO", $sformatf("Host cleared TIMEOUT after %0d clocks (limit %0d)", t.clear_lat, max_clear))
    endfunction
endclass

class soc_timeout_test extends soc_base_test;
    `uvm_component_utils(soc_timeout_test)
    cc_monitor          ccm;
    soc_timeout_checker chk;
    virtual cc_if       vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        n_frames = 3; gap_min = 70000; gap_max = 80000;
    endfunction

    function void build_phase(uvm_phase phase);
        soc_scoreboard::type_id::set_type_override(soc_timeout_sb::get_type());   
        super.build_phase(phase);                                                  
        ccm = cc_monitor::type_id::create("ccm", this);
        chk = soc_timeout_checker::type_id::create("chk", this);
        if (!uvm_config_db #(virtual cc_if)::get(this, "", "cc_vif", vif))
            `uvm_fatal("NOVIF", "cc_vif missing")
    endfunction

    function void connect_phase(uvm_phase phase);
        ccm.ap.connect(chk.imp);
    endfunction

    function void check_phase(uvm_phase phase);
        int n_acc = env.sb.n_acc;
        `uvm_info("TO", $sformatf("accepted %0d, RUN %0d, TIMEOUT %0d, ERR_CNT %0d, DROP_CNT %0d, GATHER writes %0d, DONE %0d",
                                  n_acc, chk.n_run, chk.n_timeout, vif.err_cnt, vif.drop_cnt,
                                  ccm.n_gather_wr, ccm.n_done), UVM_NONE)
        if (n_acc < 2)
            `uvm_error("TO", $sformatf("only %0d frames accepted, need 2 or more to see recovery", n_acc))
        if (chk.n_timeout != n_acc)
            `uvm_error("TO", $sformatf("%0d TIMEOUTs for %0d accepted frames", chk.n_timeout, n_acc))
        if (int'(vif.err_cnt) != chk.n_timeout)
            `uvm_error("TO", $sformatf("ERR_CNT = %0d, expected %0d", vif.err_cnt, chk.n_timeout))
        if (vif.drop_cnt != 0)
            `uvm_error("TO", $sformatf("DROP_CNT = %0d, frames came while the cluster was busy", vif.drop_cnt))
        if (ccm.n_gather_wr != 0)
            `uvm_error("TO", $sformatf("%0d partial-result writes after TIMEOUT", ccm.n_gather_wr))
        if (ccm.n_done != 0)
            `uvm_error("TO", $sformatf("DONE set %0d times", ccm.n_done))
        if (vif.slot_st != 0 || vif.cl_busy != 0)
            `uvm_error("TO", $sformatf("Host not idle at end: SLOT0_ST %0d, CL_BUSY %0d", vif.slot_st, vif.cl_busy))
    endfunction
endclass
