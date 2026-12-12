// 파형 저장 (선택). 빌드 명령에 --trace-fst 와 이 파일을 추가하면 soc_tb_top 안에 자동으로 들어간다(bind).
// 실행할 때 +WAVE=<파일이름.fst> 를 붙이면 그 파일로 전체 파형을 저장한다. 안 붙이면 저장하지 않는다.
//   +WAVE_START=<클럭>  이 클럭부터 저장 (기본 0)
//   +WAVE_STOP=<클럭>   이 클럭까지 저장 (기본 끝까지)
module soc_wave;
    initial begin
        string f;
        int start = 0, stop = 0;
        if ($value$plusargs("WAVE=%s", f)) begin
            void'($value$plusargs("WAVE_START=%d", start));
            void'($value$plusargs("WAVE_STOP=%d", stop));
            $dumpfile(f);
            $dumpvars(0, soc_tb_top);
            if (start > 0) begin
                $dumpoff;
                repeat (start) @(posedge soc_tb_top.clk);
                $dumpon;
            end
            if (stop > start) begin
                repeat (stop - start) @(posedge soc_tb_top.clk);
                $dumpoff;
            end
            $display("[WAVE] %s: clock %0d to %s", f, start, stop > start ? $sformatf("%0d", stop) : "end");
        end
    end
endmodule

bind soc_tb_top soc_wave u_wave ();
