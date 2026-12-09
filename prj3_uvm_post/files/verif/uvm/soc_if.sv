// UVM 테스트벤치 인터페이스
interface cam_if (input logic clk);
    logic       vsync = 0, valid = 0;
    logic [7:0] data  = '0;
endinterface

interface gpio_if (input logic clk);
    logic [11:0] out;
    logic [11:0] in = 12'h001;
endinterface

// 수동 감시용: DMA 가 Shared RAM 에 쓰는 워드와 전송 완료
interface bus_if (input logic clk);
    logic       dma_wr;
    logic [9:0] dma_addr;
    logic [11:0] dma_data;
    logic       dma_done;
    logic       rst_n;
endinterface

// 수동 감시용: Cluster Controller 와 Host 시스템 변수 (TIMEOUT 시험)
interface cc_if (input logic clk);
    logic        rst_n;
    logic        wrst_n;              // 1 = Worker 실행 중 (RUN 상태)
    logic        timeout_bit, done_bit; // CC_STAT.TIMEOUT, CC_STAT.DONE
    logic        evt_cluster;         // CLUSTER 인터럽트 이벤트 (1클럭 펄스)
    logic        gather_we;           // GATHER: 부분 결과를 Shared RAM 에 쓰는 클럭
    logic [11:0] err_cnt, drop_cnt;   // Host Firmware 의 ERR_CNT, DROP_CNT (Shared RAM)
    logic [11:0] slot_st, cl_busy;    // SLOT0_ST, CL_BUSY
endinterface

// 수동 감시용: Host CPU 버스 (POST 시험). 0x200 이상이면 System Bus Controller 로 간다.
interface host_if (input logic clk);
    logic        rst_n;
    logic [9:0]  addr;                // Host CPU 주소
    logic        we;                  // 1 = 쓰기
    logic [11:0] wdata, rdata;        // 쓰는 값, 읽은 값 (Shared RAM 은 고장 주입이 적용된 값)
    logic        boot;                // BOOT_CTRL.BOOT: 1 = 아직 부트로더
endinterface
