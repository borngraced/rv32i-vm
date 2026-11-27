const std = @import("std");
const Io = std.Io;
const print = std.debug.print;

const comd = @import("instr/compressed.zig");
const cst = @import("constant.zig");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var args = init.minimal.args.iterate();
    _ = args.next();
    const path = args.next() orelse @panic("cannot find program bin");

    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    var emulator = try Emulator.init(alloc, io, path);

    while (emulator.state == .Running) {
        const instr = emulator.fetch();
        try emulator.decodeExecute(instr);
        try std.Io.sleep(io, .fromMilliseconds(40), .awake);
    }
}

const State = union(enum) { Running, Halt, Trap: []u8 };

const Emulator = struct {
    pc: u32,
    state: State,
    register: [32]u32,
    memory: []u8,

    const Self = @This();

    fn init(alloc: std.mem.Allocator, io: Io, path: []const u8) !Self {
        print("path: {s}\n", .{path});
        const file = try std.Io.Dir.cwd().openFile(io, path, .{ .mode = .read_only });
        defer file.close(io);

        const file_len = try file.length(io);
        var file_reader = file.reader(io, &.{});
        const reader = &file_reader.interface;
        const mem = try reader.readAllocShort(alloc, file_len);

        const p_memory = try alloc.alloc(u8, cst.MEMORY_SIZE);
        @memcpy(p_memory[0..file_len], mem);

        print("Program Loaded. PC=(0x0). Length=(0x{x:0>4})\n", .{file_len});
        return .{ .pc = 0, .state = .Running, .memory = p_memory, .register = undefined };
    }

    // TODO: respect instr format before incr pc
    fn incPC(self: *Self, by: cst.PcAddrFormat) void {
        const size: u8 = switch (by) {
            cst.PcAddrFormat.Standard => 4,
            cst.PcAddrFormat.Compressed => 2,
        };

        self.pc +%= size;
    }

    // TODO: also expect instructions to be of type compressed(16bits) not just 32
    fn fetch(self: Self) cst.Instruction {
        const instr = self.memReadU16(self.pc);
        if (instr & 0b11 != 0b11) {
            print("0x{x:0>2}\n", .{instr});
            return .{ .Compressed = instr };
        }

        const instr32 = self.memRead(self.pc);
        print("0x{x:0>4}\n", .{instr32});
        return .{ .Standard = instr32 };
    }

    fn regRead(self: Self, reg: u32) u32 {
        if (reg == 0) return 0;
        return self.register[reg];
    }

    fn regWrite(self: *Self, reg: u32, value: u32) void {
        if (reg == 0) return;
        self.register[reg] = value;
    }

    fn decodeExecute(self: *Self, instr: cst.Instruction) !void {
        switch (instr) {
            cst.Instruction.Standard => |i| try self.decodeExecuteSInstr(i),

            cst.Instruction.Compressed => |i| try self.DecodeExecuteCInstr(i),
        }
    }

    fn decodeExecuteSInstr(self: *Self, instr: u32) !void {
        const rawcode = @as(usize, (instr & 0x7F));
        print("opcode {b:0>7}\n", .{rawcode});
        const opcode: cst.IFormat = @bitCast(rawcode); // 0b1111111

        switch (opcode) { //I-type => [LB, LW, LH]
            cst.IFormat.Rtype => {
                const funct7 = (instr >> 25) & 0x7F;
                const funct3 = (instr >> 12) & 0x7;
                const rs2 = self.regRead((instr >> 20) & 0x1F);
                const rs1 = self.regRead((instr >> 15) & 0x1F);
                const dr = (instr >> 7) & 0x1F;

                if (funct7 == 0x0 and funct3 == 0x0) {
                    // ADD
                    self.regWrite(dr, rs2 + rs1);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("ADD 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ dr, rs2, rs1 });
                    return;
                }

                if (funct7 == 0x20 and funct3 == 0x0) {
                    // SUB
                    const result: i64 = rs1 - rs2;
                    self.regWrite(dr, @intCast(result));
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("SUB 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ dr, rs2, rs1 });
                    return;
                }

                if (funct7 == 0x0 and funct3 == 0x7) {
                    // AND
                    self.regWrite(dr, rs2 & rs1);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("AND 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ dr, rs2, rs1 });
                    return;
                }

                if (funct7 == 0x0 and funct3 == 0x2) {
                    // SLT
                    const rs1_signed: i32 = @bitCast(rs1);
                    const rs2_signed: i32 = @bitCast(rs1);
                    if (rs1_signed < rs2_signed) {
                        self.regWrite(dr, 1);
                    } else {
                        self.regWrite(dr, 0);
                    }

                    self.incPC(cst.PcAddrFormat.Standard);
                    print("SLT 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ dr, rs2, rs1 });
                    return;
                }

                if (funct7 == 0x0 and funct3 == 0x3) {
                    // SLTU
                    if (rs1 < rs2) {
                        self.regWrite(dr, 1);
                    } else {
                        self.regWrite(dr, 0);
                    }

                    self.incPC(cst.PcAddrFormat.Standard);
                    print("SLTU 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ dr, rs2, rs1 });
                    return;
                }
                if (funct7 == 0x0 and funct3 == 0x1) {
                    // SLL - Logical Left Shift
                    self.regWrite(dr, rs1 << @as(u5, @intCast((rs2 & 0x1F))));
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("SLL 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ dr, rs2, rs1 });
                    return;
                }
                if ((funct7 == 0x0 or funct7 == 0x20) and funct3 == 0x5) {
                    // SRL - Logical Right Shift
                    // SRA - Arithmetic Right Shift
                    self.regWrite(dr, rs1 >> @as(u5, @intCast((rs2 & 0x1F))));
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("{s} 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ if (funct7 == 0x20) "SRA" else "SRL", dr, rs2, rs1 });
                    return;
                }
                if (funct7 == 0x0 and funct3 == 0x4) {
                    // XOR - Exclusive OR
                    self.regWrite(dr, rs1 ^ rs2);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("XOR 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ dr, rs2, rs1 });
                    return;
                }
                if (funct7 == 0x0 and funct3 == 0x6) {
                    // OR - OR
                    self.regWrite(dr, rs1 | rs2);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("OR 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ dr, rs2, rs1 });
                    return;
                }
            },
            cst.IFormat.Immtype => {
                const funct3 = (instr >> 12) & 0x7;
                const dr = (instr >> 7) & 0x1F;
                const sr1 = (instr >> 15) & 0x1F;
                const sr1_value = self.regRead(sr1);
                const imm12 = sext(instr >> 20, 12);

                if (funct3 == 0x0) {
                    // ADDI = Add immediate
                    self.regWrite(dr, imm12 +% sr1_value);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("ADDI 0x{x:0>4}, 0x{x:0>4}, 0x{x:0>4}\n", .{ dr, sr1, imm12 });
                }

                if (funct3 == 0x6) {
                    // ORI
                    self.regWrite(dr, imm12 | sr1_value);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("ORI 0x{x:0>4}, 0x{x:0>4}, 0x{x:0>4}\n", .{ dr, sr1, imm12 });
                }
                if (funct3 == 0x4) {
                    // XORI - Exclusive OR Immediate
                    self.regWrite(dr, imm12 ^ sr1_value);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("XORI 0x{x:0>4}, 0x{x:0>4}, 0x{x:0>4}\n", .{ dr, sr1, imm12 });
                }

                if (funct3 == 0x7) {
                    // ANDI = AND immediate
                    self.regWrite(dr, sr1_value & sext(imm12, 12));
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("ANDI 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ dr, sr1, imm12 });
                    return;
                }

                const funct7 = (instr >> 25) & 0x1F;
                if (funct3 == 0x5 or (funct7 == 0x20 and funct3 == 5)) {
                    // SRLI = Logical Right Shift Immediate
                    // SRAI = Arithmetic Right Shift Immediate
                    self.regWrite(dr, sr1 >> @as(u5, @intCast((imm12 & 0x1F))));
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("{s} 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ if (funct7 == 0x20) "SRAI" else "SRLI", dr, sr1, imm12 });
                    return;
                }

                if (funct3 == 0x1) {
                    // SLLI  = Logical Left Shift Immediate
                    self.regWrite(dr, sr1 << @as(u5, @intCast((imm12 & 0x1F))));
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("SLLI 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ dr, sr1, imm12 });
                    return;
                }

                if (funct3 == 0x2) {
                    // SLTI
                    const rs1_signed: i32 = @bitCast(sr1);
                    const offset_signed: i32 = @bitCast(imm12);
                    if (rs1_signed < offset_signed) {
                        self.regWrite(dr, 1);
                    } else {
                        self.regWrite(dr, 0);
                    }

                    self.incPC(cst.PcAddrFormat.Standard);
                    print("SLTI 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ dr, sr1, imm12 });
                    return;
                }

                if (funct3 == 0x3) {
                    // SLTUI
                    if (sr1 < imm12) {
                        self.regWrite(dr, 1);
                    } else {
                        self.regWrite(dr, 0);
                    }

                    self.incPC(cst.PcAddrFormat.Standard);
                    print("SLTUI 0x{x:0>4},0x{x:0>4},0x{x:0>4}\n", .{ dr, sr1, imm12 });
                    return;
                }
            },
            cst.IFormat.Itype => {
                const funct3 = (instr >> 12) & 0x7;
                const dr = (instr >> 7) & 0x1F;
                const sr1 = (instr >> 15) & 0x1F;
                const offset = sext(instr >> 20, 12);
                const val = self.memRead(self.regRead(sr1) +% offset);

                if (funct3 == 0x0) {
                    // LB = Load Byte.
                    self.regWrite(dr, sext(val & 0xFF, 8));
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("LB 0x{x:0>4}, 0x{x:0>4}({d})\n", .{ dr, sr1, offset });
                }
                if (funct3 == 0x1) {
                    // LH = Load Halfword
                    self.regWrite(dr, sext(val & 0xFFFF, 16));
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("LH 0x{x:0>4}, 0x{x:0>4}({d})\n", .{ dr, sr1, offset });
                }
                if (funct3 == 0x2) {
                    // LW = Load Word
                    self.regWrite(dr, val);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("LW 0x{x:0>4}, 0x{x:0>4}({d})\n", .{ dr, sr1, offset });
                    return;
                }
                if (funct3 == 0x3) {
                    // LBU = Load Byte Unsigned.
                    self.regWrite(dr, val & 0xFF);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("LBU 0x{x:0>4}, 0x{x:0>4}({d})\n", .{ dr, sr1, offset });
                }
                if (funct3 == 0x5) {
                    // LHU = Load Byte Unsigned.
                    self.regWrite(dr, val & 0xFFFF);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("LHU 0x{x:0>4}, 0x{x:0>4}({d})\n", .{ dr, sr1, offset });
                }
            },
            cst.IFormat.Stype => {
                const funct3 = (instr >> 12) & 0x7;
                const sr1 = (instr >> 15) & 0x1F;
                const sr2 = (instr >> 20) & 0x1F;

                const imm5 = (instr >> 7) & 0x1F;
                const imm7 = instr >> 25;
                const offset = sext((imm7 << 5) | imm5, 12);
                const addr = self.regRead(sr1) +% offset;
                const value = self.regRead(sr2);

                if (funct3 == 0x0) {
                    // SB - Store Byte
                    self.memWrite(addr, value & 0xFF);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("SB 0x{x:0>4}, 0x{x:0>4}, 0x{x:0>4}(0x{x:0>4})\n", .{
                        sr2,
                        sr1,
                        addr,
                        offset,
                    });
                }

                if (funct3 == 0x1) {
                    // SH - Store HalfWord
                    self.memWrite(addr, value & 0xFFFF);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("SH 0x{x:0>4}, 0x{x:0>4}, 0x{x:0>4}(0x{x:0>4})\n", .{
                        sr2,
                        sr1,
                        addr,
                        offset,
                    });
                }

                if (funct3 == 0x2) {
                    // SW - Store Word
                    self.memWrite(addr, value);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("SW 0x{x:0>4}, 0x{x:0>4}, 0x{x:0>4}(0x{x:0>4})\n", .{
                        sr2,
                        sr1,
                        addr,
                        offset,
                    });
                }
            },
            cst.IFormat.Btype => {
                const funct3 = (instr >> 12) & 0x7;
                const sr1 = (instr >> 15) & 0x1F;
                const sr2 = (instr >> 20) & 0x1F;

                print("funct3:{d}\n", .{funct3});

                if (funct3 == 0x0 and @as(i64, self.regRead(sr1)) == @as(i64, self.regRead(sr2))) {
                    // BEQ - branch eqaul
                    const offset = btype_offset(instr);
                    self.pc +%= offset;
                    print("BEQ 0x{x:0>4}, 0x{x:0>4} {d}\n", .{ sr1, sr2, offset });
                    return;
                }

                if (funct3 == 0x1 and @as(i64, self.regRead(sr1)) != @as(i64, self.regRead(sr2))) {
                    // BNE - branch not equal
                    const offset = btype_offset(instr);
                    self.pc +%= offset;
                    print("BNE 0x{x:0>4}, 0x{x:0>4} {d}\n", .{ sr1, sr2, offset });
                    return;
                }

                if (funct3 == 0x4 and @as(i64, self.regRead(sr1)) < @as(i64, self.regRead(sr2))) {
                    // BLT - branch less than
                    const offset = btype_offset(instr);
                    self.pc +%= offset;
                    print("BLT 0x{x:0>4}, 0x{x:0>4} {d}\n", .{ sr1, sr2, offset });
                    return;
                }

                if (funct3 == 0x5 and @as(i64, self.regRead(sr1)) >= @as(i64, self.regRead(sr2))) {
                    // BGE - branch greater or equal
                    const offset = btype_offset(instr);
                    self.pc +%= offset;
                    print("BGE 0x{x:0>4}, 0x{x:0>4} {d}\n", .{ sr1, sr2, offset });
                    return;
                }

                if (funct3 == 0x6 and self.regRead(sr1) < self.regRead(sr2)) {
                    // BLTU - branch less than unsigned
                    const offset = btype_offset(instr);
                    self.pc +%= offset;
                    print("BLTU 0x{x:0>4}, 0x{x:0>4} {d}\n", .{ sr1, sr2, offset });
                    return;
                }

                if (funct3 == 0x7 and self.regRead(sr1) < self.regRead(sr2)) {
                    // BGEU - brnach greater than unsigned
                    const offset = btype_offset(instr);
                    self.pc +%= offset;
                    print("BGEU 0x{x:0>4}, 0x{x:0>4} {d}\n", .{ sr1, sr2, offset });
                    return;
                }

                self.incPC(cst.PcAddrFormat.Standard);
            },
            cst.IFormat.Jtype => {
                const dr = (instr >> 7) & 0x1F;
                // const offset = sext((instr >> 20) & 0x7FF, 11);

                var offset: u32 = instr >> 31;
                offset <<= 8;
                offset |= (instr >> 12) & 0xFF;
                offset <<= 1;
                offset |= (instr >> 20) & 0x1;
                offset <<= 10;
                offset |= (instr >> 21) & 0x3FF;
                offset = sext(offset << 1, 20);

                self.regWrite(dr, self.pc + 4);
                self.pc +%= offset;
                print("JAL 0x{x:0>4}, {d}\n", .{ dr, offset });
            },
            cst.IFormat.JRtype => {
                const funct3 = (instr >> 12) & 0x7;
                if (funct3 == 0) {
                    const dr = (instr >> 7) & 0x1F;
                    const sr1 = (instr >> 15) & 0x1F;

                    // var offset = (instr >> 31) << 8;
                    // offset |= ((instr >> 12) & 0xFF); // imm19_12
                    // offset <<= 1;
                    // offset |= ((instr >> 20) & 0x1); // imm11
                    // offset <<= 10;
                    // offset |= ((instr >> 21) & 0x3FF); // imm10_1

                    const offset = sext((instr >> 20), 12);
                    const jaddr = (self.regRead(sr1) +% offset) & ~@as(u32, 1);

                    const pc = self.pc + 4;
                    self.regWrite(dr, pc);
                    self.pc = jaddr;

                    print("JALR 0x{x:0>4}, 0x{x:0>4}, 0x{x:0>4}\n", .{ dr, sr1, offset });
                }
            },
            cst.IFormat.Utype => {
                // LUI
                const dr = (instr >> 7) & 0x1F;
                const imm20: u32 = instr >> 12;
                self.regWrite(dr, sext(imm20 << 12, 20));
                self.incPC(cst.PcAddrFormat.Standard);
                print("LUI 0x:{x:0>4}, 0x:{x:0>4}\n", .{ dr, imm20 });
            },

            cst.IFormat.AUIPC => {
                const dr = (instr >> 7) & 0x1F;
                const imm20: u32 = instr >> 12;
                self.regWrite(dr, sext(imm20 << 12, 20) +% self.pc);
                self.incPC(cst.PcAddrFormat.Standard);
                // print("d: 0x:{x:0>4} pc_before:{} pc_after:{}\n", .{ self.reg_read(dr), pc_before, self.pc });
                print("AUIPC 0x:{x:0>4}, 0x:{x:0>4}\n", .{ dr, imm20 });
            },

            cst.IFormat.System => {
                const funct20 = instr >> 20;
                if (funct20 == 0) {
                    // ecall
                    const call_code = self.regRead(@backingInt(cst.R.X17));
                    if (call_code == 10) {
                        // exit call
                        const status_code = self.regRead(@backingInt(cst.R.X0));
                        print("ECALL code:{d}, status:{d}\n", .{ call_code, status_code });
                        std.process.exit(@intCast(status_code));
                    }

                    if (call_code == 4) {
                        const D = packed struct {
                            b3: u8,
                            b2: u8,
                            b1: u8,
                            b0: u8,
                        };
                        // print 0 terminated string
                        const base_addr = self.regRead(@backingInt(cst.R.X10));
                        var count: u32 = 0;

                        while (true) {
                            const d: D = @bitCast(self.memRead(base_addr + count));
                            // TODO: print to stdout not stderr
                            print("{c}", .{d.b3});
                            print("{c}", .{d.b2});
                            print("{c}", .{d.b1});
                            print("{c}", .{d.b0});
                            if (d.b0 == 0 or d.b1 == 0 or d.b2 == 0 or d.b3 == 0) {
                                break;
                            }
                            count += 4;
                        }
                        print("\n", .{});

                        self.incPC(cst.PcAddrFormat.Standard);
                        print("ECALL code:{d}, base_addr:{d}\n", .{ call_code, base_addr });
                        return;
                    }

                    print("Unrecognized call_code :{} {b:0>32}\n", .{ call_code, instr });
                }
            },
        }
        return;
    }

    fn DecodeExecuteCInstr(self: *Self, instr: u16) !void {
        const c_instr = try comd.Compressed.tryFrom(instr);

        switch (c_instr) {
            comd.Compressed.CJ => |cj| {
                switch (cj.funct3()) {
                    0x1 => {
                        const offset = cj.offset();
                        self.regWrite(cst.LR, self.pc +% 2);
                        print("RETURN ADDRESS: {d}\n", .{self.pc +% 2});
                        self.pc +%= offset;
                        print("C.JAL 0x{x:0>4}, {d}\n", .{ cst.LR, offset });
                    },
                    0x5 => {
                        const offset = cj.offset();
                        self.pc +%= offset;
                        print("C.J 0x{x:0>4}, {d}\n", .{ cst.LR, offset });
                    },
                    else => unreachable,
                }
            },
            comd.Compressed.CR => |i| {
                const funct4 = i.get_funct4();
                const dr = i.get_dr();
                const rs2 = i.get_rs2();
                const signBit = funct4 & 0x1 == 1;
                switch (funct4 >> 1) {
                    0x2 => {},
                    0x4 => {
                        if (!rs2.isZero() and !dr.isZero() and signBit) {
                            self.regWrite(dr, self.regRead(dr) + self.regRead(rs2));
                            print("C.ADD 0x{x:0>4}, 0x{x:0>4}, 0x{x:0>4}\n", .{ dr, dr, rs2 });
                            self.incPC(.Compressed);
                        }
                        if (!rs2.isZero() and !dr.isZero() and !signBit) {
                            self.regWrite(dr, self.regRead(rs2));
                            print("C.MV 0x{x:0>4}, X0, 0x{x:0>4}\n", .{ dr, rs2 });
                            self.incPC(.Compressed);
                        }
                        if (!dr.isZero() and rs2.isZero() == cst.ZR and !signBit) {
                            self.pc = self.regRead(dr);
                            print("C.JR X0, 0({x:0>4}) {x:0>4}\n", .{ dr, self.regRead(dr) });
                        }
                        if (!dr.isZero() and signBit and rs2.isZero()) {
                            const t = self.pc + 2;
                            self.pc = self.regRead(dr);
                            self.regWrite(cst.LR, t);
                            print("C.JALR X0, 0({x:0>4})\n", .{dr});
                        }

                        // HINTS:
                    },
                    else => return,
                }
            },
            comd.Compressed.CA => {},
            comd.Compressed.CB => {},
            comd.Compressed.CI => |i| {
                const quad = i.getQuad();
                const dr = i.getDR();
                const imm6 = i.getImm6();
                const funct3 = i.getFunct3();
                switch (funct3) {
                    0x0 => {
                        if (!dr.isZero() and imm6 != 0) {
                            self.regWrite(dr, self.regRead(dr) + imm6);
                            print("C.ADDI 0x{x:0>4}, {d}\n", .{ dr, imm6 });
                        }
                        if (imm6 == cst.ZR) {
                            print("C.NOP 0x{x:0>4}, {d}\n", .{ dr, imm6 });
                        }
                        // HINTS:
                    },
                    0x2 => {
                        switch (quad) {
                            .Q1 => {
                                if (!dr.isZero()) {
                                    self.regWrite(dr, imm6);
                                    print("C.LI 0x{x:0>4}, {d}\n", .{ dr, imm6 });
                                }
                            },
                            .Q2 => {
                                if (!dr.isZero()) {
                                    const offset = i.getLWSPOffset();
                                    const data = self.memRead(self.regRead(cst.SP) +% offset);
                                    print("DATA {} SP 0x{x:0>4}\n", .{ data, self.regRead(cst.SP) });
                                    self.regWrite(dr, data);
                                    print("C.LWSP 0x{x:0>4}, {d}(sp)\n", .{ dr, offset });
                                }
                            },
                            else => return,
                        }
                        // HINTS:
                    },
                    0x3 => {
                        if (imm6 != 0) {
                            self.regWrite(dr, self.regRead(cst.SP) + imm6 << 4);
                            print("C.ADDIW 0x{x:0>4}, {d}\n", .{ dr, imm6 });
                        }
                    },
                    else => {
                        return;
                    },
                }
                self.incPC(.Compressed);
            },
            comd.Compressed.CL => {},
            comd.Compressed.CS => |i| {
                const funct3 = i.get_funct3();
                const rs1 = i.get_rs1();
                const rs2 = i.get_rs2();
                const offset = i.get_offset();
                switch (funct3) {
                    0x2 => {
                        const eAddr = offset +% self.regRead(rs1);
                        self.memWrite(eAddr, self.regRead(rs2));
                        print("C.SW 0x{x:0>4}, {}(0x{x:0>4})\n", .{
                            rs2, offset, rs1,
                        });
                    },
                    else => return,
                }

                self.incPC(.Compressed);
                return;
            },
            comd.Compressed.CSS => |i| {
                const funct3 = i.get_funct3();
                const rs2 = i.get_rs2();
                const offset = i.get_offset();

                if (funct3 == 0x6) {
                    const eAddr = offset +% self.regRead(cst.SP);
                    self.memWrite(eAddr, self.regRead(rs2));
                    print("C.SWSP 0x{x:0>4}, {}(0x{x:0>4})\n", .{
                        rs2, offset, cst.SP,
                    });

                    self.incPC(.Compressed);
                    return;
                }
            },
            comd.Compressed.CIW => |i| {
                const imm = i.get_imm();
                const rd = i.get_dr();
                if (imm != 0) {
                    self.regWrite(rd, self.regRead(rd) + imm);
                    print("C.ADDI 0x{x:0>4}, {d}\n", .{ rd, imm });
                }
                self.incPC(.Compressed);
                return;
            },
        }
    }

    fn memRead(self: Self, addr: cst.AddressU32) u32 {
        // print("0x{x:0>4}\n", .{addr});
        var val: u32 = self.memory[addr +% 3];
        val <<= 8;
        val |= self.memory[addr +% 2];
        val <<= 8;
        val |= self.memory[addr +% 1];
        val <<= 8;
        val |= self.memory[addr];

        return val;
    }

    fn memReadU16(self: Self, addr: cst.AddressU16) u16 {
        // print("0x{x:0>4}\n", .{addr});
        var val: u16 = self.memory[addr +% 1];
        val <<= 8;
        val |= self.memory[addr];
        return val;
    }

    // fn mem_read_byte(self: Self, addr: Address) u32 {
    //     print("0x{x:0>4}\n", .{addr});
    //     var val: u32 = self.memory[addr +% 3];
    //     val <<= 8;
    //     val |= self.memory[addr +% 2];
    //     val <<= 8;
    //     val |= self.memory[addr +% 1];
    //     val <<= 8;
    //     val |= self.memory[addr];

    //     return val;
    // }

    fn memWrite(self: *Self, addr: u32, data: u32) void {
        self.memory[addr] = @intCast(data & 0xFF);
        self.memory[addr +% 1] = @intCast((data >> 8) & 0xFF);
        self.memory[addr +% 2] = @intCast((data >> 16) & 0xFF);
        self.memory[addr +% 3] = @intCast((data >> 24) & 0xFF);
    }
};

fn btype_offset(instr: u32) u32 {
    var offset = instr >> 31; // bit 12
    offset <<= 1;
    offset |= (instr >> 7) & 0x1; // bit 11
    offset <<= 6;
    offset |= (instr >> 25) & 0x3F; // bits 10:5
    offset <<= 4;
    offset |= (instr >> 8) & 0xF; // bits 4:1

    offset = sext(offset, 12) *% 2;
    return offset;
}

// ADDI r2, r2, #-4;
// fn sext(val: u32, bit_count: u16) u32 {
//     const setbit: u16 = 0x1;
//     const b: u32 = val >> @intCast(bit_count - setbit);

//     if ((b & setbit) == setbit) {
//         return val | (~@as(u32, 0) << @intCast(bit_count));
//     }

//     return val;
// }

// ref: baer_with_a_beer
fn sext(u: u32, comptime bits: u5) u32 {
    return @bitCast(@as(i32, @as(
        @Int(.signed, bits),

        @bitCast(@as(
            @Int(.unsigned, bits),
            @truncate(u),
        )),
    )));
}

test "test_sext_32" {
    // lui sp, #-1(2 bits = 11)
    const imm: u32 = 0b11;
    const immcast: u32 = sext(imm, 2);
    try std.testing.expectEqual(~@as(u32, 0), immcast);
}

test "test_sext_idiomatic" {
    // lui sp, #-1(2 bits = 11)
    const imm: u32 = 0b11;
    const immcast: u32 = sext(imm, 2);
    // print("{b}", .{immcast});
    try std.testing.expectEqual(~@as(u32, 0), immcast);
}

test "store word" {
    var store: [4]u8 = .{ 0, 0, 0, 0 };
    const data: u32 = 3275;

    store[0] = @as(u8, data & 0xFF);
    store[1] = @as(u8, (data >> 8) & 0xFF);
    store[2] = @as(u8, (data >> 16) & 0xFF);
    store[3] = @as(u8, (data >> 24) & 0xFF);

    //load
    var val: u32 = store[3];
    val <<= 8;
    val |= store[2];
    val <<= 8;
    val |= store[1];
    val <<= 8;
    val |= store[0];

    try std.testing.expectEqual(data, val);
}

test "off_last_low_bit" {
    const bits: u32 = 0b111101;
    try std.testing.expectEqual(0b111100, bits & ~@as(u32, 1));
}

test "concacenate_bits" {
    const instr: u32 = 0b11111100111001111101110011100011;
    const expected: u32 = 0b111111101100;
    var offset = instr >> 31; // bit 12
    offset <<= 1;
    offset |= (instr >> 7) & 0x1; // bit 11
    offset <<= 6;
    offset |= (instr >> 25) & 0x3F; // bits 10:5
    offset <<= 4;
    offset |= (instr >> 8) & 0xF; // bits 4:1
    try std.testing.expectEqual(expected, offset);
}

// test "signed_comparison" {
//     const a: u32 = @as(u32, sext(0b11, 2));
//     const c: i64 = @truncate(@as(i64, a));
//     const b: u32 = 40;

//     try std.testing.expect(!(b > a));
//     try std.testing.expect(b > c);
// }

// test "auto_arithmetic_right_shift" {
//     const a = -5;

//     const result = a >> 2;
//     print("result: {d}\n", .{result});
// }
