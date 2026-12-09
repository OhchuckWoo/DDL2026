// Host 버스 감시 (수동 monitor: 핀을 움직이지 않고 보기만 한다).
// Host CPU 가 시스템 버스(주소 0x200 이상: Shared RAM, 레지스터)에 접근할 때마다 host_acc 하나를 보낸다.
// 0x200 미만(Boot ROM, Host SRAM: 명령어 가져오기 포함)은 보지 않는다.
class host_acc extends uvm_sequence_item;
    bit [9:0]  addr;
    bit        we;            // 1 = 쓰기, 0 = 읽기
    bit [11:0] data;          // 쓰기면 쓴 값, 읽기면 읽은 값
    longint    cyc;           // 리셋 해제 후 클럭 번호
    `uvm_object_utils(host_acc)
    function new(string name = "host_acc"); super.new(name); endfunction
    function string convert2string();
        return $sformatf("%s %03h %s %03h", we ? "write" : "read ", addr, we ? "<-" : "->", data);
    endfunction
endclass

class host_monitor extends uvm_monitor;
    `uvm_component_utils(host_monitor)
    virtual host_if vif;
    uvm_analysis_port #(host_acc) ap;
    int n_acc = 0;

    function new(string name, uvm_component parent); super.new(name, parent); ap = new("ap", this); endfunction
    function void build_phase(uvm_phase phase);
        if (!uvm_config_db #(virtual host_if)::get(this, "", "host_vif", vif))
            `uvm_fatal("NOVIF", "host_vif missing")
    endfunction

    // 클럭 가운데(negedge)에서 본다: 주소와 비동기 읽기 데이터가 안정된 때.
    // 주소가 같은 클럭이 이어지는 동안을 접근 하나로 묶는다. Host 는 접근 사이에 Boot ROM/Host SRAM 에서
    // 명령어를 가져오므로 주소가 바뀐다. SW 는 2클럭: 첫 클럭은 주소만(we = 0), 둘째 클럭에 we = 1.
    // 그래서 접근 중에 we = 1 이 한 번이라도 있으면 쓰기, 없으면 읽기(첫 클럭에 읽힌 값)로 보낸다.
    host_acc cur;                       // 진행 중인 접근 (주소가 바뀌면 보냄)
    task run_phase(uvm_phase phase);
        longint cyc = 0;
        wait (vif.rst_n === 1'b1);
        forever begin
            @(negedge vif.clk);
            cyc++;
            if (cur != null && vif.addr != cur.addr) send();
            if (vif.addr >= 10'h200) begin
                if (cur == null) begin
                    cur = host_acc::type_id::create("acc");
                    cur.addr = vif.addr;
                    cur.we   = 0;
                    cur.data = vif.rdata;
                    cur.cyc  = cyc;
                end
                if (vif.we) begin cur.we = 1; cur.data = vif.wdata; end
            end
        end
    endtask

    function void send();
        n_acc++;
        `uvm_info("HOSTMON", cur.convert2string(), UVM_HIGH)
        ap.write(cur);
        cur = null;
    endfunction

    // 시뮬레이션이 끝날 때 진행 중이던 접근도 보낸다 (예: HALT 직전의 쓰기). check_phase 보다 먼저 실행된다.
    function void extract_phase(uvm_phase phase);
        if (cur != null) send();
    endfunction
endclass
