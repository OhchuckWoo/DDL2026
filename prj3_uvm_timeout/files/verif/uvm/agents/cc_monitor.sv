// Cluster Controller 감시 (수동 monitor: 핀을 움직이지 않고 보기만 한다).
// Worker 가 한 번 실행될 때마다(wrst_n = 1 인 구간 = RUN 상태) cc_run_item 하나를 보낸다.
// RUN 이 TIMEOUT 으로 끝났으면 Host 가 TIMEOUT 비트를 지울 때까지 기다렸다가 보낸다.
class cc_run_item extends uvm_sequence_item;
    longint t_start;          // RUN 첫 클럭 (리셋 해제 후 클럭 번호)
    int     len;              // RUN 길이: wrst_n = 1 이었던 클럭 수
    bit     timeout;          // RUN 이 끝난 클럭에 CC_STAT.TIMEOUT
    bit     evt;              // 같은 클럭에 CLUSTER 이벤트 펄스
    int     clear_lat = -1;   // TIMEOUT 이 켜진 뒤 Host 가 지우기까지 클럭 (-1: 해당 없음)
    `uvm_object_utils(cc_run_item)
    function new(string name = "cc_run_item"); super.new(name); endfunction
    function string convert2string();
        return $sformatf("RUN start %0d, len %0d, timeout %0b, evt %0b, cleared after %0d",
                         t_start, len, timeout, evt, clear_lat);
    endfunction
endclass

class cc_monitor extends uvm_monitor;
    `uvm_component_utils(cc_monitor)
    virtual cc_if vif;
    uvm_analysis_port #(cc_run_item) ap;
    int n_gather_wr = 0;      // GATHER 쓰기 클럭 수 (부분 결과를 Shared RAM 에 쓴 횟수)
    int n_done      = 0;      // CC_STAT.DONE 이 켜진 횟수
    cc_run_item wait_clr;     // TIMEOUT 비트가 지워지길 기다리는 RUN

    function new(string name, uvm_component parent); super.new(name, parent); ap = new("ap", this); endfunction
    function void build_phase(uvm_phase phase);
        if (!uvm_config_db #(virtual cc_if)::get(this, "", "cc_vif", vif))
            `uvm_fatal("NOVIF", "cc_vif missing")
    endfunction

    // 신호는 posedge 에 바뀌므로 negedge 에 읽는다 (경쟁 없음)
    task run_phase(uvm_phase phase);
        cc_run_item it;
        longint cyc = 0;
        bit run = 0, last_done = 0;
        wait (vif.rst_n === 1'b1);
        forever begin
            @(negedge vif.clk);
            cyc++;
            if (vif.gather_we) n_gather_wr++;
            if (vif.done_bit && !last_done) n_done++;
            last_done = vif.done_bit;
            if (vif.wrst_n && !run) begin                 // RUN 시작
                run = 1;
                it = cc_run_item::type_id::create("run");
                it.t_start = cyc;
            end else if (!vif.wrst_n && run) begin        // RUN 끝
                run = 0;
                it.len     = int'(cyc - it.t_start);
                it.timeout = vif.timeout_bit;
                it.evt     = vif.evt_cluster;
                if (it.timeout) wait_clr = it;
                else ap.write(it);
            end
            if (wait_clr != null && !vif.timeout_bit) begin // Host 가 TIMEOUT 을 지움
                wait_clr.clear_lat = int'(cyc - (wait_clr.t_start + wait_clr.len));
                ap.write(wait_clr);
                wait_clr = null;
            end
        end
    endtask

    function void check_phase(uvm_phase phase);
        if (wait_clr != null)
            `uvm_error("CCMON", $sformatf("TIMEOUT never cleared by Host: %s", wait_clr.convert2string()))
    endfunction
endclass
