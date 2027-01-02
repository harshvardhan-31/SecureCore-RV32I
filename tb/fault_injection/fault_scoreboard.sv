`timescale 1ns / 1ps
`include "fault_types.svh"

module fault_scoreboard;

    int cat_total      [0:6];
    int cat_pass       [0:6];
    int cat_fail       [0:6];
    int cat_undetected [0:6];
    int cat_inconc     [0:6];
    int cat_notsup     [0:6];

    initial begin
        for (int i = 0; i < 7; i++) begin
            cat_total[i]      = 0;
            cat_pass[i]       = 0;
            cat_fail[i]       = 0;
            cat_undetected[i] = 0;
            cat_inconc[i]     = 0;
            cat_notsup[i]     = 0;
        end
    end

    function automatic string res_str(input fault_res_e r);
        case (r)
            RES_PASS:          return "PASS";
            RES_FAIL:          return "FAIL";
            RES_UNDETECTED:    return "UNDETECTED";
            RES_INCONCLUSIVE:  return "INCONCLUSIVE";
            RES_NOT_SUPPORTED: return "NOT_SUPPORTED";
            default:           return "NOT_RUN";
        endcase
    endfunction

    function automatic string cat_str(input fault_cat_e c);
        case (c)
            CAT_NONCE_MGR:  return "Nonce manager";
            CAT_KEY_MGR:    return "Key manager";
            CAT_AUTH_CTRL:  return "Authorization";
            CAT_CRYPTO:     return "Crypto control";
            CAT_SEC_MON:    return "Security monitor";
            CAT_FAULT_CTRL: return "Recovery controller";
            CAT_PROC_BUS:   return "Processor/bus";
            default:        return "Unknown";
        endcase
    endfunction

    task automatic record_fault(
        input string      fault_id,
        input fault_cat_e cat,
        input string      target_mod,
        input string      target_sig,
        input string      ftype,
        input int         inj_cyc,
        input int         dur_cyc,
        input bit         detected,
        input bit         contained,
        input bit         recovered,
        input fault_res_e res,
        input string      notes
    );
        cat_total[int'(cat)]++;
        case (res)
            RES_PASS:          cat_pass[int'(cat)]++;
            RES_FAIL:          cat_fail[int'(cat)]++;
            RES_UNDETECTED:    cat_undetected[int'(cat)]++;
            RES_INCONCLUSIVE:  cat_inconc[int'(cat)]++;
            RES_NOT_SUPPORTED: cat_notsup[int'(cat)]++;
            default: ;
        endcase

        $display("[FI_REC] id=%s cat=%s mod=%s sig=%s type=%s cyc=%0d dur=%0d det=%0b cont=%0b rec=%0b res=%s note=%s",
                 fault_id, cat_str(cat), target_mod, target_sig, ftype,
                 inj_cyc, dur_cyc, detected, contained, recovered, res_str(res), notes);
    endtask

    function automatic string cat_str_idx(input int idx);
        case (idx)
            0: return "Nonce manager";
            1: return "Key manager";
            2: return "Authorization";
            3: return "Crypto control";
            4: return "Security monitor";
            5: return "Recovery controller";
            6: return "Processor/bus";
            default: return "Unknown";
        endcase
    endfunction

    task automatic print_summary();
        $display("=================================================================");
        $display("Day 29 Fault Injection Scoreboard Summary");
        $display("-----------------------------------------------------------------");
        for (int i = 0; i < 7; i++) begin
            $display("  %-20s | Total=%2d Pass=%2d Fail=%2d Undet=%2d Inconc=%2d NotSup=%2d",
                     cat_str_idx(i), cat_total[i], cat_pass[i], cat_fail[i],
                     cat_undetected[i], cat_inconc[i], cat_notsup[i]);
        end
        $display("=================================================================");
    endtask

endmodule
