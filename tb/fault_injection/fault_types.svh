`ifndef FAULT_TYPES_SVH
`define FAULT_TYPES_SVH

typedef enum int {
    FT_NONE               = 0,
    FT_BIT_FLIP           = 1,
    FT_STUCK_AT_0         = 2,
    FT_STUCK_AT_1         = 3,
    FT_TRANSIENT_ASSERT   = 4,
    FT_TRANSIENT_DEASSERT = 5,
    FT_STATE_CORRUPTION   = 6,
    FT_HANDSHAKE_FAULT    = 7,
    FT_RESET_INTER        = 8
} fault_type_e;

typedef enum int {
    CAT_NONCE_MGR  = 0,
    CAT_KEY_MGR    = 1,
    CAT_AUTH_CTRL  = 2,
    CAT_CRYPTO     = 3,
    CAT_SEC_MON    = 4,
    CAT_FAULT_CTRL = 5,
    CAT_PROC_BUS   = 6
} fault_cat_e;

typedef enum int {
    RES_PASS          = 0,
    RES_FAIL          = 1,
    RES_UNDETECTED    = 2,
    RES_INCONCLUSIVE  = 3,
    RES_NOT_SUPPORTED = 4,
    RES_NOT_RUN       = 5
} fault_res_e;

`endif
