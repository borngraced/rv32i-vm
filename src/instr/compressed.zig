pub const InstrError = error{ InvalidQuadrant, InvalidCompressedFormat, Unimplemented };
pub const Quadrant = enum(u5) {
    Q0,
    Q1,
    Q2,

    fn try_from(raw: u5) !Quadrant {
        return switch (raw) {
            0x00 => Quadrant.Q0,
            0x01 => Quadrant.Q1,
            0x10 => Quadrant.Q2,
            else => return InstrError.InvalidQuadrant,
        };
    }
};

// C-Register
pub const CR = packed struct {
    funct4: u4,
    rd_rs1: u5,
    rs2: u5,
    op: u2, // 0b10
};

// C-Immediate
pub const CI = packed struct {
    funct3: u3,
    imm12: u1,
    dr: u5,
    imm4_2: u3,
    imm7_6: u2,
    op: u2, // 0b10
};
// C-Stack Relative Store
pub const CSS = packed struct {
    funct3: u3,
    imm5_2: u4,
    imm7_6: u2,
    rs2: u5,
    op: u2, // 0b10
};
// C-Immediate wide
pub const CIW = packed struct {
    funct3: u3,
    imm5_4: u2,
    imm9_6: u4,
    imm2: u1,
    imm3: u1,
    rd: u3,
    op: u2,
};
// C-Load
pub const CL = packed struct {
    funct3: u3,
    imm12_10: u3,
    rs1: u3,
    imm2: u1,
    imm6: u1,
    rd: u3,
    op: u2,
};
// C-Store
pub const CS = packed struct {
    funct3: u3,
    imm12_10: u3,
    rs1: u3,
    imm2: u1,
    imm6: u1,
    rs2: u3,
    op: u2,
};
// C-Arithmetic
pub const CA = packed struct {
    funct6: u6,
    rd_rs1: u3,
    funct2: u2,
    rs2: u3,
    op: u2,
};
// C-Branch
pub const CB = packed struct { funct3: u3, imm8: u1, imm4_3: u2, rs1: u3, imm7_6: u2, imm2_1: u2, imm5: u1, op: u2 };
// C-Jump
pub const CJ = packed struct {
    _funct3: u3,
    imm11: u1,
    imm4: u1,
    imm9_8: u2,
    imm10: u1,
    imm6: u1,
    imm7: u1,
    imm3_1: u3,
    imm5: u1,
    opcode: u2,

    const Self = @This();
    pub fn funct3(self: Self) u3 {
        return self._funct3;
    }
    pub fn offset(self: Self) u16 {
        var _offset: u16 = self.imm11;
        _offset <<= 1;
        _offset |= self.imm10;
        _offset <<= 2;
        _offset |= self.imm9_8;
        _offset <<= 1;
        _offset |= self.imm7;
        _offset <<= 1;
        _offset |= self.imm6;
        _offset <<= 1;
        _offset |= self.imm5;
        _offset <<= 1;
        _offset |= self.imm4;
        _offset <<= 3;
        _offset |= self.imm3_1;
        _offset <<= 1;

        return _offset;
    }
};

pub const Compressed = union(enum) {
    CR: CR,
    CI: CI,
    CSS: CSS,
    CIW: CIW,
    CL: CL,
    CS: CS,
    CA: CA,
    CB: CB,
    CJ: CJ,

    pub const Self = @This();
    pub fn try_from(instr: u16) !Self {
        const quad = try Quadrant.try_from(@as(u5, @intCast(instr & 0x3)));
        const cif = (instr >> 13);

        switch (quad) {
            Quadrant.Q0 => {
                return switch (cif) {
                    0x0 => .{ .CIW = @as(CIW, @bitCast(instr)) },
                    0x2 => .{ .CL = @as(CL, @bitCast(instr)) },
                    0x6 => .{ .CS = @as(CS, @bitCast(instr)) },
                    else => return InstrError.Unimplemented,
                };
            },
            Quadrant.Q1 => {
                return switch (cif) {
                    0x0 => .{ .CI = @as(CI, @bitCast(instr)) },
                    0x1 => {
                        if (((instr >> 7) & 0x1F) == 0) {
                            return .{ .CJ = @as(CJ, @bitCast(instr)) };
                        } else {
                            return .{ .CI = @as(CI, @bitCast(instr)) };
                        }
                        return InstrError.Unimplemented;
                    },
                    0x2, 0x3 => .{ .CI = @as(CI, @bitCast(instr)) },
                    0x4 => {
                        if ((instr >> 12) & 0x1 == 0) {
                            return .{ .CA = @as(CA, @bitCast(instr)) };
                        }

                        const bit11_10 = instr >> 10 & 0x3;
                        if (bit11_10 == 0x0 or bit11_10 == 0x1 or bit11_10 == 0x2) {
                            return .{ .CB = @as(CB, @bitCast(instr)) };
                        }

                        return InstrError.Unimplemented;
                    },
                    0x5 => .{ .CJ = @as(CJ, @bitCast(instr)) },
                    0x6, 0x7 => .{ .CB = @as(CB, @bitCast(instr)) },
                    else => InstrError.Unimplemented,
                };
            },
            Quadrant.Q2 => {
                return switch (cif) {
                    0x0, 0x2 => .{ .CI = @as(CI, @bitCast(instr)) },
                    0x4 => .{ .CR = @as(CR, @bitCast(instr)) },
                    0x6 => .{ .CSS = @as(CSS, @bitCast(instr)) },
                    else => InstrError.Unimplemented,
                };
            },
        }
    }
};
