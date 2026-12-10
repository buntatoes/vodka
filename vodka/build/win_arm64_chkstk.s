// ARM64 Windows PE stack probe (__chkstk)
.text
.globl __chkstk
__chkstk:
  lsl x16, x15, #4
  mov x17, sp
1:
  cmp x16, #4096
  b.le 2f
  sub x17, x17, #4096
  ldr xzr, [x17]
  sub x16, x16, #4096
  b 1b
2:
  sub x17, x17, x16
  ldr xzr, [x17]
  ret
