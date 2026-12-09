// POST 실패 시험: Shared RAM 한 주소에 고장(비트 고정)을 넣고, 부트로더의 POST(Power-On Self-Test)가
// 그 고장을 찾아 GPIO_OUT = 0xFFF 를 내고 멈추는지 본다.
//   실행: +UVM_TESTNAME=soc_post_test +SHARED_FAULT=<주소>,<마스크>,<값>   (모두 16진수)
//   예: +SHARED_FAULT=2a0,004,000  주소 0x2A0 의 bit2 를 0 으로 고정 (board/mem/sram_async.sv 가 읽을 때 적용)
//
// 부트로더 POST (sw/boot/bootloader.s)
//   패턴 0x555: 0x200-0x3BF 에 모두 쓰고, 처음부터 다시 읽어 비교 -> 패턴 0xAAA 로 한 번 더
//   다르면 GPIO_OUT = 0xFFF, HALT
//
// 확인하는 것
//   1. 기준 모델이 고장 주소, 마스크, 값으로 Host 버스 접근 순서를 미리 계산하고, 실제 접근을 하나하나 비교
//      (쓴 주소와 값, 읽은 주소와 값, 어느 패턴의 어느 주소에서 멈추는지, 마지막에 GPIO_OUT <- 0xFFF)
//   2. 그 뒤 Host 버스 접근이 하나도 없음 (HALT): Flash 복사, BOOT_CTRL 쓰기, 레지스터 설정 없음
//   3. BOOT 가 1 그대로 (Host Firmware 로 넘어가지 않음)
//   4. GPIO 출력은 0xFFF 한 번뿐, 끝까지 0xFFF 유지
//   5. 카메라 프레임이 와도 받아들이지 않음 (DMA 복사 없음), Worker 실행 없음

// Scoreboard: 이 시험에서는 GPIO 출력이 0xFFF 하나여야 정상이다.
// 기존 soc_scoreboard 는 GPIO_OUT 을 (frame_id = 위 8비트, class = 아래 4비트) 로 읽는다. 0xFFF 는 frame_id 255, class 15.
// 받아들인 프레임이 없으니 기본으로는 "frame_id 255 was never accepted" 오류가 난다.
// 그래서 factory 로 이 class 를 대신 끼우고, 예상표(expected)에 frame_id 255 -> class 15 하나만 넣어 둔다.
// 그러면 0xFFF 는 일치(n_match), 다른 값은 모두 기존 코드가 오류로 잡는다.
class soc_post_sb extends soc_scoreboard;
    `uvm_component_utils(soc_post_sb)
    function new(string name, uvm_component parent);
        super.new(name, parent);
        expected[255] = 15;             // GPIO_OUT = 0xFFF: POST 실패 표시
    endfunction
    function void report_phase(uvm_phase phase);
        `uvm_info("SB", $sformatf("camera frames %0d, accepted %0d, outputs %0d, matched 0xFFF %0d (expected: one 0xFFF, no frame accepted)",
                                  n_cam, n_acc, n_out, n_match), UVM_NONE)
        if (n_out != 1 || n_match != 1)
            `uvm_error("SB", $sformatf("%0d GPIO outputs (%0d were 0xFFF), expected exactly one 0xFFF", n_out, n_match))
        if (n_acc != 0)
            `uvm_error("SB", $sformatf("%0d frames accepted after POST failure", n_acc))
    endfunction
endclass

// 기준 모델 + 비교: host_monitor 의 방송을 받는다
class soc_post_checker extends uvm_component;
    `uvm_component_utils(soc_post_checker)
    uvm_analysis_imp #(host_acc, soc_post_checker) imp;
    int        f_addr;                  // 고장 주소 (+SHARED_FAULT)
    bit [11:0] f_mask, f_val;
    host_acc   exp_q [$];               // 예상 접근 순서
    int        n_exp = 0;               // 예상 접근 수
    bit [11:0] fail_pat, fail_rd;       // 예상: 멈출 패턴, 그때 읽힐 값
    int        fail_addr = -1;          // 예상: 멈출 주소
    int        n_ok = 0, n_bad = 0, n_after = 0;
    longint    t_fail = -1;             // GPIO_OUT <- 0xFFF 를 쓴 클럭
    int        n_w [2], n_r [2];        // 패턴별 쓰기/읽기 수 (보고용)

    function new(string name, uvm_component parent); super.new(name, parent); imp = new("imp", this); endfunction

    function void build_phase(uvm_phase phase);
        string s;
        int a, m, v;
        if (!$value$plusargs("SHARED_FAULT=%s", s))
            `uvm_fatal("POST", "run with +SHARED_FAULT=<addr>,<mask>,<value> (hex), e.g. +SHARED_FAULT=2a0,004,000")
        if ($sscanf(s, "%h,%h,%h", a, m, v) != 3)
            `uvm_fatal("POST", $sformatf("bad +SHARED_FAULT=%s", s))
        f_addr = a; f_mask = m[11:0]; f_val = v[11:0];
        predict();
        if (fail_addr < 0)
            `uvm_fatal("POST", $sformatf("fault %s is never seen by POST: address must be 0x200-0x3BF, mask nonzero", s))
        `uvm_info("POST", $sformatf("fault addr %03h mask %03h value %03h -> predict: pattern %03h fails at %03h (reads %03h), %0d Host accesses",
                                    f_addr, f_mask, f_val, fail_pat, fail_addr, fail_rd, n_exp), UVM_NONE)
    endfunction

    function void expect_acc(int addr, bit we, bit [11:0] data);
        host_acc e = host_acc::type_id::create("exp");
        e.addr = addr; e.we = we; e.data = data;
        exp_q.push_back(e);
        n_exp++;
    endfunction

    // 기준 모델: 부트로더 POST 가 할 일을 그대로 계산한다
    function void predict();
        bit [11:0] pats [2] = '{12'h555, 12'hAAA};
        int lo = soc_pkg::SHARED_BASE, hi = soc_pkg::MMIO_BASE;
        for (int p = 0; p < 2; p++) begin
            for (int a = lo; a < hi; a++) expect_acc(a, 1, pats[p]);
            for (int a = lo; a < hi; a++) begin
                bit [11:0] rd = pats[p];
                if (a == f_addr) rd = (rd & ~f_mask) | (f_val & f_mask);   // sram_async 와 같은 식
                expect_acc(a, 0, rd);
                if (rd != pats[p]) begin
                    fail_pat = pats[p]; fail_addr = a; fail_rd = rd;
                    expect_acc(soc_pkg::GPIO_OUT, 1, 12'hFFF);
                    return;
                end
            end
        end
    endfunction

    function void write(host_acc t);
        host_acc e;
        if (exp_q.size() == 0) begin                    // POST 실패 뒤: HALT 했어야 한다
            n_after++;
            if (n_after <= 5)
                `uvm_error("POST", $sformatf("Host bus access after POST failure (should HALT): %s", t.convert2string()))
            return;
        end
        e = exp_q.pop_front();
        if (t.addr != e.addr || t.we != e.we || t.data != e.data) begin
            n_bad++;
            if (n_bad <= 5)
                `uvm_error("POST", $sformatf("access %0d: got %s, expected %s", n_ok + n_bad, t.convert2string(), e.convert2string()))
        end else begin
            n_ok++;
            if (t.addr < soc_pkg::MMIO_BASE) begin
                int p = n_ok > 2 * soc_pkg::SHARED_SIZE;      // 첫 패턴: 쓰기 448 + 읽기 448
                if (t.we) n_w[p]++; else n_r[p]++;
            end
        end
        if (exp_q.size() == 0) begin
            t_fail = t.cyc;
            `uvm_info("POST", $sformatf("POST stopped at clock %0d: last read %03h -> %03h, then %s",
                                        t.cyc, fail_addr, fail_rd, t.convert2string()), UVM_LOW)
        end
    endfunction

    function void check_phase(uvm_phase phase);
        if (exp_q.size() != 0)
            `uvm_error("POST", $sformatf("POST did not finish as predicted: %0d accesses missing, next expected %s",
                                         exp_q.size(), exp_q[0].convert2string()))
        if (n_bad > 0)
            `uvm_error("POST", $sformatf("%0d accesses differ from the model", n_bad))
        if (n_after > 0)
            `uvm_error("POST", $sformatf("%0d Host bus accesses after POST failure", n_after))
    endfunction
endclass

class soc_post_test extends soc_base_test;
    `uvm_component_utils(soc_post_test)
    host_monitor     hmon;
    soc_post_checker chk;
    virtual host_if  hvif;
    virtual cc_if    cvif;
    virtual gpio_if  gvif;
    int n_wrun = 0;                     // Worker 리셋이 풀린 횟수

    function new(string name, uvm_component parent);
        super.new(name, parent);
        // 부팅 대기(25,000클럭) 뒤 프레임 3개: Host 가 멈췄으니 아무것도 받아들이지 않아야 한다
        n_frames = 3; gap_min = 3000; gap_max = 5000; drain = 20000;
    endfunction

    function void build_phase(uvm_phase phase);
        soc_scoreboard::type_id::set_type_override(soc_post_sb::get_type());   // factory 바꿔 끼우기
        super.build_phase(phase);                                               // env 생성
        hmon = host_monitor::type_id::create("hmon", this);
        chk  = soc_post_checker::type_id::create("chk", this);
        if (!uvm_config_db #(virtual host_if)::get(this, "", "host_vif", hvif)) `uvm_fatal("NOVIF", "host_vif missing")
        if (!uvm_config_db #(virtual cc_if)::get(this, "", "cc_vif", cvif))     `uvm_fatal("NOVIF", "cc_vif missing")
        if (!uvm_config_db #(virtual gpio_if)::get(this, "", "gpio_vif", gvif)) `uvm_fatal("NOVIF", "gpio_vif missing")
    endfunction

    function void connect_phase(uvm_phase phase);
        hmon.ap.connect(chk.imp);
    endfunction

    task run_phase(uvm_phase phase);
        fork
            forever @(posedge cvif.wrst_n) n_wrun++;
        join_none
        super.run_phase(phase);         // 부팅 대기, 프레임, drain
    endtask

    // 시험이 끝난 뒤 전체 결과 확인 (run_phase 다음, report_phase 전)
    function void check_phase(uvm_phase phase);
        `uvm_info("POST", $sformatf("POST fail at pattern %03h address %03h (read %03h) as predicted: clock %0d, matched %0d/%0d accesses (0x555 W%0d R%0d, 0xAAA W%0d R%0d), after %0d, BOOT %0b, GPIO_OUT %03h, worker runs %0d",
                                    chk.fail_pat, chk.fail_addr, chk.fail_rd, chk.t_fail, chk.n_ok, chk.n_exp,
                                    chk.n_w[0], chk.n_r[0], chk.n_w[1], chk.n_r[1], chk.n_after,
                                    hvif.boot, gvif.out, n_wrun), UVM_NONE)
        if (hvif.boot !== 1'b1)
            `uvm_error("POST", "BOOT = 0: the bootloader went on to the Host Firmware after POST failure")
        if (gvif.out !== 12'hFFF)
            `uvm_error("POST", $sformatf("GPIO_OUT = %03h at the end, expected 0xFFF", gvif.out))
        if (n_wrun != 0)
            `uvm_error("POST", $sformatf("Workers ran %0d times after POST failure", n_wrun))
    endfunction
endclass
