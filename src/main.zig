const std = @import("std");
const Io = std.Io;
const print = std.debug.print;

const ci = @import("instr/compressed.zig");
const si = @import("instr/standard.zig");
const cst = @import("constant.zig");
const PcAddrFormat = cst.PcAddrFormat;
const Instruction = cst.Instruction;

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
    fn fetch(self: Self) Instruction {
        const instr = self.memReadU16(self.pc);
        if (instr & 0b11 != 0b11) {
            // print("0x{x:0>2}\n", .{instr});
            return .{ .Compressed = instr };
        }

        const instr32 = self.memRead(self.pc);
        // print("0x{x:0>4}\n", .{instr32});
        return .{ .Standard = instr32 };
    }

    fn regRead(self: Self, reg: cst.R) u32 {
        if (reg.isZero()) return 0;
        return self.register[@backingInt(reg)];
    }

    fn regWrite(self: *Self, reg: cst.R, value: u32) void {
        if (reg.isZero()) return;
        self.register[@backingInt(reg)] = value;
    }

    fn decodeExecute(self: *Self, instr: Instruction) !void {
        switch (instr) {
            Instruction.Standard => |i| try self.decodeExecuteSInstr(i),
            Instruction.Compressed => |i| try self.DecodeExecuteCInstr(i),
        }
    }

    fn decodeExecuteSInstr(self: *Self, raw: u32) !void {
        const instr = try si.Standard.tryFrom(raw); // 0b1111111

        switch (instr) {
            si.Standard.Rtype => |i| {
                const funct7 = i.getFunct7();
                const funct3 = i.getFunct3();
                const rs1 = i.getRs1();
                const rs2 = i.getRs2();
                const rs2Val = self.regRead(rs1);
                const rs1Val = self.regRead(rs2);
                const dr = i.getDr();

                if (funct7 == 0x0 and funct3 == 0x0) {
                    // ADD
                    self.regWrite(dr, rs2Val + rs1Val);
                    self.incPC(PcAddrFormat.Standard);
                    print("add {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                    return;
                }

                if (funct7 == 0x20 and funct3 == 0x0) {
                    // SUB
                    const result: i64 = rs1Val - rs2Val;
                    self.regWrite(dr, @intCast(result));
                    self.incPC(PcAddrFormat.Standard);
                    print("sub {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                    return;
                }

                if (funct7 == 0x0 and funct3 == 0x7) {
                    // AND
                    self.regWrite(dr, rs2Val & rs1Val);
                    self.incPC(PcAddrFormat.Standard);
                    print("and {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                    return;
                }

                if (funct7 == 0x0 and funct3 == 0x2) {
                    // SLT
                    const rs1_signed: i32 = @bitCast(rs1Val);
                    const rs2_signed: i32 = @bitCast(rs1Val);
                    if (rs1_signed < rs2_signed) {
                        self.regWrite(dr, 1);
                    } else {
                        self.regWrite(dr, 0);
                    }

                    self.incPC(PcAddrFormat.Standard);
                    print("slt {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                    return;
                }

                if (funct7 == 0x0 and funct3 == 0x3) {
                    // SLTU
                    if (rs1Val < rs2Val) {
                        self.regWrite(dr, 1);
                    } else {
                        self.regWrite(dr, 0);
                    }

                    self.incPC(PcAddrFormat.Standard);
                    print("sltu {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                    return;
                }
                if (funct7 == 0x0 and funct3 == 0x1) {
                    // SLL - Logical Left Shift
                    self.regWrite(dr, rs1Val << @as(u5, @intCast((rs2Val & 0x1F))));
                    self.incPC(PcAddrFormat.Standard);
                    print("sll {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                    return;
                }
                if ((funct7 == 0x0 or funct7 == 0x20) and funct3 == 0x5) {
                    // SRL - Logical Right Shift
                    // SRA - Arithmetic Right Shift
                    self.regWrite(dr, rs1Val >> @as(u5, @intCast((rs2Val & 0x1F))));
                    self.incPC(PcAddrFormat.Standard);
                    print("{s} {s},{d},{d}\n", .{ if (funct7 == 0x20) "sra" else "srl", dr.id(), rs2Val, rs1Val });
                    return;
                }
                if (funct7 == 0x0 and funct3 == 0x4) {
                    // XOR - Exclusive OR
                    self.regWrite(dr, rs1Val ^ rs2Val);
                    self.incPC(PcAddrFormat.Standard);
                    print("xor {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                    return;
                }
                if (funct7 == 0x0 and funct3 == 0x6) {
                    // OR - OR
                    self.regWrite(dr, rs1Val | rs2Val);
                    self.incPC(PcAddrFormat.Standard);
                    print("or {s},{s},{s}\n", .{ dr.id(), rs2.id(), rs1.id() });
                    return;
                }
            },
            si.Standard.Itype => |i| {
                const funct7 = i.getFunct7();
                const funct3 = i.getFunct3();
                const dr = i.getDr();
                const sr1 = i.getSr1();
                const offsetOrImm = i.getOffset();
                const sr1Value = self.regRead(sr1);
                switch (i.getOpcode()) {
                    0x3 => {
                        const val = self.memRead(sr1Value +% offsetOrImm);
                        switch (funct3) {
                            0x0 => {
                                // LB = Load Byte.
                                self.regWrite(dr, si.sext(val & 0xFF, 8));
                                print("lb {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x1 => {
                                // LH = Load Halfword
                                self.regWrite(dr, si.sext(val & 0xFFFF, 16));
                                print("lh {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x2 => {
                                // LW = Load Word
                                self.regWrite(dr, val);
                                print("lw {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x3 => {
                                // LBU = Load Byte Unsigned.
                                self.regWrite(dr, val & 0xFF);
                                print("lbu {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x4 => {
                                // LHU = Load Byte Unsigned.
                                self.regWrite(dr, val & 0xFFFF);
                                print("lhu {s}, {s}({d})\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            else => return, // TODO
                        }
                        self.incPC(PcAddrFormat.Standard);
                    },
                    0x67 => {
                        const jaddr = (self.regRead(sr1) +% offsetOrImm) & ~@as(u32, 1);
                        const oldPC = self.pc + 4;
                        self.regWrite(dr, oldPC);
                        self.pc = jaddr;
                        print("jalr 0x{x:0>4}, 0x{x:0>4}, 0x{x:0>4}\n", .{ dr, sr1.id(), offsetOrImm });
                    },
                    0x13 => {
                        switch (funct3) {
                            0x0 => {
                                self.regWrite(dr, offsetOrImm +% sr1Value);
                                self.incPC(cst.PcAddrFormat.Standard);
                                print("addi {s}, {s}, {d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x1 => {
                                self.regWrite(dr, sr1Value << @as(u5, @intCast((offsetOrImm & 0x1F))));
                                self.incPC(cst.PcAddrFormat.Standard);
                                print("slli {s},{s},{}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                                return;
                            },
                            0x2 => {
                                const rs1_signed: i32 = @bitCast(sr1Value);
                                const offset_signed: i32 = @bitCast(offsetOrImm);
                                if (rs1_signed < offset_signed) {
                                    self.regWrite(dr, 1);
                                } else {
                                    self.regWrite(dr, 0);
                                }
                                self.incPC(cst.PcAddrFormat.Standard);
                                print("slti {s},{s},{d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                                return;
                            },
                            0x3 => {
                                if (sr1Value < offsetOrImm) {
                                    self.regWrite(dr, 1);
                                } else {
                                    self.regWrite(dr, 0);
                                }
                                self.incPC(cst.PcAddrFormat.Standard);
                                print("sltui {s},{s},{d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                                return;
                            },
                            0x4 => {
                                self.regWrite(dr, offsetOrImm ^ sr1Value);
                                self.incPC(cst.PcAddrFormat.Standard);
                                print("xori {s}, {s}, {d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x5 => {
                                // SRLI = Logical Right Shift Immediate
                                // SRAI = Arithmetic Right Shift Immediate
                                self.regWrite(dr, sr1Value >> @as(u5, @intCast((offsetOrImm & 0x1F))));
                                self.incPC(cst.PcAddrFormat.Standard);
                                print("{s} {s},{s},{d}\n", .{ if (offsetOrImm == 0x20) "srai" else "srli", dr.id(), sr1.id(), offsetOrImm });
                                return;
                            },
                            0x6 => {
                                self.regWrite(dr, offsetOrImm | sr1Value);
                                self.incPC(cst.PcAddrFormat.Standard);
                                print("ori {s}, {s}, {d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                            },
                            0x7 => {
                                self.regWrite(dr, sr1Value & offsetOrImm);
                                self.incPC(cst.PcAddrFormat.Standard);
                                print("andi {s},{s},{d}\n", .{ dr.id(), sr1.id(), offsetOrImm });
                                return;
                            },
                        }
                    },
                    0x73 => {
                        switch (funct7) {
                            0x0 => {
                                // ecall
                                const callCode = self.regRead(cst.R.X17);
                                switch (callCode) {
                                    10 => {
                                        // exit call
                                        const status_code = self.regRead(cst.R.X0);
                                        print("ECALL code:{d}, status:{d}\n", .{ callCode, status_code });
                                        std.process.exit(@intCast(status_code));
                                    },
                                    4 => {
                                        const D = packed struct {
                                            b3: u8,
                                            b2: u8,
                                            b1: u8,
                                            b0: u8,
                                        };
                                        // print 0 terminated string
                                        const base_addr = self.regRead(cst.R.X10);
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
                                        print("ECALL code:{d}, base_addr:{d}\n", .{ callCode, base_addr });
                                        return;
                                    },
                                    else => {
                                        print("Unrecognized call_code :{}\n", .{callCode});
                                        return;
                                    },
                                }
                            },
                            else => return, // TODO
                        }
                    },
                    else => return, // TODO
                }
            },
            si.Standard.Stype => |i| {
                const funct3 = i.getFunct3();
                const sr1 = i.getSr1();
                const sr2 = i.getSr2();
                const offset = i.getImm12();
                const addr = self.regRead(sr1) +% offset;
                const value = self.regRead(sr2);

                switch (funct3) {
                    0x0 => {
                        // SB - Store Byte
                        self.memWrite(addr, value & 0xFF);
                        self.incPC(cst.PcAddrFormat.Standard);
                        print("sb {s}, {s}, 0x{x:0>4}(0x{x:0>4})\n", .{
                            sr2.id(),
                            sr1.id(),
                            addr,
                            offset,
                        });
                    },
                    0x1 => {
                        // SH - Store HalfWord
                        self.memWrite(addr, value & 0xFFFF);
                        self.incPC(cst.PcAddrFormat.Standard);
                        print("sh {s}, {s}, 0x{x:0>4}(0x{x:0>4})\n", .{
                            sr2.id(),
                            sr1.id(),
                            addr,
                            offset,
                        });
                    },
                    0x2 => {

                        // SW - Store Word
                        self.memWrite(addr, value);
                        self.incPC(cst.PcAddrFormat.Standard);
                        print("sw {s}, {d}({s})\n", .{
                            sr2.id(),
                            @as(i32, @bitCast(offset)),
                            sr1.id(),
                        });
                    },
                    else => return, // TODO
                }
            },
            si.Standard.Btype => |i| {
                const funct3 = i.getFunct3();
                const sr1 = i.getSr1();
                const sr2 = i.getSr2();
                const offset = i.getOffset();
                switch (funct3) {
                    0x0 => {
                        if (@as(i64, self.regRead(sr1)) == @as(i64, self.regRead(sr2))) {
                            // BEQ - branch eqaul
                            self.pc +%= offset;
                            print("beq {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                    },
                    0x1 => {
                        if (@as(i64, self.regRead(sr1)) != @as(i64, self.regRead(sr2))) {
                            // BNE - branch not equal
                            self.pc +%= offset;
                            print("bne {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                    },
                    0x4 => {
                        if (@as(i64, self.regRead(sr1)) < @as(i64, self.regRead(sr2))) {
                            // BLT - branch less than
                            self.pc +%= offset;
                            print("blt {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                    },
                    0x5 => {
                        if (@as(i64, self.regRead(sr1)) >= @as(i64, self.regRead(sr2))) {
                            // BGE - branch greater or equal
                            self.pc +%= offset;
                            print("bge {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                    },
                    0x6 => {
                        if (self.regRead(sr1) < self.regRead(sr2)) {
                            // BLTU - branch less than unsigned
                            self.pc +%= offset;
                            print("bltu {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                    },
                    0x7 => {
                        if (self.regRead(sr1) < self.regRead(sr2)) {
                            // BGEU - brnach greater than unsigned
                            self.pc +%= offset;
                            print("bgeu {s}, {s} {d}\n", .{ sr1.id(), sr2.id(), offset });
                            return;
                        }
                    },
                    else => return, // TODO
                }

                self.incPC(cst.PcAddrFormat.Standard);
            },
            si.Standard.Jtype => |i| {
                const dr = i.getDr();
                const offset = si.sext(i.getOffset(), 20) << 1;
                self.regWrite(dr, self.pc + 4);
                self.pc +%= offset;
                print("jal {s}, {d}\n", .{ dr.id(), offset });
            },
            si.Standard.Utype => |i| {
                const dr = i.getDr();
                if (i.isAUIPC()) {
                    const imm20 = i.getImm20(true);
                    self.regWrite(dr, imm20 +% self.pc);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("auipc {s}, 0x:{x:0>4}\n", .{ dr.id(), imm20 });
                } else {
                    // LUI
                    const imm20 = i.getImm20(false);
                    self.regWrite(dr, imm20);
                    self.incPC(cst.PcAddrFormat.Standard);
                    print("lui {s}, 0x:{x:0>4}\n", .{ dr.id(), imm20 });
                }
            },
        }
        return;
    }

    fn DecodeExecuteCInstr(self: *Self, instr: u16) !void {
        const c_instr = try ci.Compressed.tryFrom(instr);

        switch (c_instr) {
            ci.Compressed.CJ => |cj| {
                switch (cj.funct3()) {
                    0x1 => {
                        const offset = cj.offset();
                        self.regWrite(cst.LR, self.pc +% 2);
                        self.pc +%= offset;
                        print("c.jal {s}, {d}\n", .{ cst.LR.id(), offset });
                    },
                    0x5 => {
                        const offset = cj.offset();
                        self.pc +%= offset;
                        print("c.j {s}, {d}\n", .{ cst.LR.id(), offset });
                    },
                    else => unreachable,
                }
            },
            ci.Compressed.CR => |i| {
                const funct4 = i.get_funct4();
                const dr = i.get_dr();
                const rs2 = i.get_rs2();
                const signBit = funct4 & 0x1 == 1;
                switch (funct4 >> 1) {
                    0x2 => {},
                    0x4 => {
                        if (!rs2.isZero() and !dr.isZero() and signBit) {
                            self.regWrite(dr, self.regRead(dr) + self.regRead(rs2));
                            print("c.add {s}, {s}, {s}\n", .{ dr.id(), dr.id(), rs2.id() });
                            self.incPC(.Compressed);
                        }
                        if (!rs2.isZero() and !dr.isZero() and !signBit) {
                            self.regWrite(dr, self.regRead(rs2));
                            print("c.mv {s}, {s}, {s}\n", .{ dr.id(), cst.ZR.id(), rs2.id() });
                            self.incPC(.Compressed);
                        }
                        if (!dr.isZero() and rs2.isZero() and !signBit) {
                            self.pc = self.regRead(dr);
                            print("c.jr X0, 0({s}) {x:0>4}\n", .{ dr.id(), self.regRead(dr) });
                        }
                        if (!dr.isZero() and signBit and rs2.isZero()) {
                            const t = self.pc + 2;
                            self.pc = self.regRead(dr);
                            self.regWrite(cst.LR, t);
                            print("c.jalr {s}, ({s})\n", .{ cst.ZR.id(), dr.id() });
                        }

                        // HINTS:
                    },
                    else => return,
                }
            },
            ci.Compressed.CA => {},
            ci.Compressed.CB => {},
            ci.Compressed.CI => |i| {
                const quad = i.getQuad();
                const dr = i.getDR();
                const imm6 = i.getImm6();
                const funct3 = i.getFunct3();
                switch (funct3) {
                    0x0 => {
                        if (!dr.isZero() and imm6 != 0) {
                            self.regWrite(dr, self.regRead(dr) + imm6);
                            print("c.addi {s}, {d}\n", .{ dr.id(), imm6 });
                        }
                        if (imm6 == @backingInt(cst.ZR)) {
                            print("c.nop {s}, {d}\n", .{ dr.id(), imm6 });
                        }
                        // HINTS:
                    },
                    0x2 => {
                        switch (quad) {
                            .Q1 => {
                                if (!dr.isZero()) {
                                    self.regWrite(dr, imm6);
                                    print("c.li {s}, {d}\n", .{ dr.id(), imm6 });
                                }
                            },
                            .Q2 => {
                                if (!dr.isZero()) {
                                    const offset = i.getLWSPOffset();
                                    const data = self.memRead(self.regRead(cst.SP) +% offset);
                                    self.regWrite(dr, data);
                                    print("c.lwsp {s}, {d}({s})\n", .{ dr.id(), offset, cst.SP.id() });
                                }
                            },
                            else => return,
                        }
                        // HINTS:
                    },
                    0x3 => {
                        if (imm6 != 0) {
                            self.regWrite(dr, self.regRead(cst.SP) + imm6 << 4);
                            print("c.addiw {s}, {d}\n", .{ dr.id(), imm6 });
                        }
                    },
                    else => {
                        return;
                    },
                }
                self.incPC(.Compressed);
            },
            ci.Compressed.CL => {},
            ci.Compressed.CS => |i| {
                const funct3 = i.get_funct3();
                const rs1 = i.get_rs1();
                const rs2 = i.get_rs2();
                const offset = i.get_offset();
                switch (funct3) {
                    0x2 => {
                        const eAddr = offset +% self.regRead(rs1);
                        self.memWrite(eAddr, self.regRead(rs2));
                        print("c.sw {s}, {}({s})\n", .{
                            rs2.id(), offset, rs1.id(),
                        });
                    },
                    else => return,
                }

                self.incPC(.Compressed);
                return;
            },
            ci.Compressed.CSS => |i| {
                const funct3 = i.get_funct3();
                const rs2 = i.get_rs2();
                const offset = i.get_offset();

                if (funct3 == 0x6) {
                    const eAddr = offset +% self.regRead(cst.SP);
                    self.memWrite(eAddr, self.regRead(rs2));
                    print("c.swsp {s}, {}({s})\n", .{
                        rs2.id(), offset, cst.SP.id(),
                    });

                    self.incPC(.Compressed);
                    return;
                }
            },
            ci.Compressed.CIW => |i| {
                const imm = i.get_imm();
                const rd = i.get_dr();
                if (imm != 0) {
                    self.regWrite(rd, self.regRead(rd) + imm);
                    print("c.addi {s}, {d}\n", .{ rd.id(), imm });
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
