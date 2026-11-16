/*
 * Room 7, TEMPORARY STUB (replaced by the Server closet in M6). Hardware idea: the same
 * single compare as room 0, so room 8 can be reached and tested before room 7 exists.
 */
`default_nettype none

module room7 (
    input  wire submit,
    input  wire en,
    input  wire match,       // ui_in == K7, from the shared comparator
    output wire door_open,
    output wire wrong
);
  wire act = submit & en;
  assign door_open = act & match;
  assign wrong     = act & ~match;
endmodule
