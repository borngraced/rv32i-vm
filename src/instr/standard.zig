const std = @import("std");
const constant = @import("../constant.zig");
const StandardInstrError = error{InvalidOpcode};
const R = constant.R;

pub const Standard = union(enum) {
    Rtype: Rtype, // 0x33,
    Itype: Itype, // 0x3,0x13,0x73
    Stype: Stype, //0x23,
    Btype: Btype, //0x63,
    Utype: Utype, // 0x37,0x17
    Jtype: Jtype, //0x6F,0x67

    const Self = @This();
    pub fn tryFrom(instr: u32) !Self {
        const rawOpCode = (instr & 0x7F);
        // std.debug.print("opcode {b:0>7}\n", .{rawOpCode});
        return switch (rawOpCode) {
            0x33 => .{ .Rtype = @as(Rtype, @bitCast(instr)) }, // Rtype
            0x13, 0x3, 0x73 => .{ .Itype = @as(Itype, @bitCast(instr)) }, // Itype
            0x23 => .{ .Stype = @as(Stype, @bitCast(instr)) }, // Stype
            0x63 => .{ .Btype = @as(Btype, @bitCast(instr)) }, // Btype
            0x17, 0x37 => .{ .Utype = @as(Utype, @bitCast(instr)) }, // Utype
            0x67, 0x6F => .{ .Jtype = @as(Jtype, @bitCast(instr)) }, // Jtype
            else => return StandardInstrError.InvalidOpcode,
        };
    }
};

const Rtype = packed struct {
    opcode: u7,
    rd: R,
    funct3: u3,
    rs1: R,
    rs2: R,
    funct7: u7,

    const Self = @This();
    pub fn getFunct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn getFunct7(self: Self) u7 {
        return self.funct7;
    }
    pub fn getRs1(self: Self) R {
        return self.rs1;
    }
    pub fn getRs2(self: Self) R {
        return self.rs2;
    }
    pub fn getDr(self: Self) R {
        return self.rd;
    }
};

const Itype = packed struct {
    opcode: u7,
    rd: R,
    funct3: u3,
    rs1: R,
    imm11_0: u12,

    const Self = @This();
    pub fn getFunct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn getDr(self: Self) R {
        return self.rd;
    }
    pub fn getSr1(self: Self) R {
        return self.rs1;
    }
    pub fn getOffset(self: Self) u32 {
        // return @as(u32, self.imm11_0) << 20;
        return sext(@as(u32, self.imm11_0), 12);
    }
    pub fn getFunct7(self: Self) u32 {
        return @as(u32, self.imm11_0);
    }
    pub fn isJALR(self: Self) u32 {
        return self.opcode == 0x67;
    }
    pub fn getOpcode(self: Self) u7 {
        return self.opcode;
    }
};

const Stype = packed struct {
    opcode: u7,
    imm4_0: u5,
    funct3: u3,
    rs1: R,
    rs2: R,
    imm11_5: u7,

    const Self = @This();
    pub fn getFunct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn getSr1(self: Self) R {
        return self.rs1;
    }
    pub fn getSr2(self: Self) R {
        return self.rs2;
    }
    pub fn getImm12(self: Self) u32 {
        var imm: u32 = 0;
        imm |= self.imm11_5;
        imm <<= 5;
        imm |= self.imm4_0;
        return sext(imm, 12);
    }
};

const Btype = packed struct {
    opcode: u7,
    imm11: u1,
    imm4_1: u4,
    funct3: u3,
    rs1: R,
    rs2: R,
    imm10_5: u6,
    imm12: u1,

    const Self = @This();
    pub fn getFunct3(self: Self) u3 {
        return self.funct3;
    }
    pub fn getSr1(self: Self) R {
        return self.rs1;
    }
    pub fn getSr2(self: Self) R {
        return self.rs2;
    }
    pub fn getOffset(self: Self) u32 {
        var offset: u32 = 0;
        offset |= self.imm12;
        offset <<= 1;
        offset |= self.imm11;
        offset <<= 6;
        offset |= self.imm10_5;
        offset <<= 4;
        offset |= self.imm4_1;
        offset <<= 1;

        return sext(offset, 12);
    }
};

const Utype = packed struct {
    opcode: u7,
    rd: R,
    imm31_12: u20,

    const Self = @This();
    pub fn getDr(self: Self) R {
        return self.rd;
    }
    pub fn getImm20(self: Self, shift: bool) u32 {
        if (shift) return sext(self.imm31_12 << 12, 20);
        return sext(self.imm31_12, 20);
    }
    pub fn isAUIPC(self: Self) bool {
        return self.opcode == 0x17;
    }
};

const Jtype = packed struct {
    opcode: u7,
    rd: R,
    imm19_12: u8,
    imm11: u1,
    imm10_1: u10,
    imm20: u1,

    const Self = @This();

    pub fn getDr(self: Self) R {
        return self.rd;
    }

    pub fn getOffset(self: Self) u32 {
        var offset: u32 = 0;
        offset |= self.imm20;
        offset <<= 8;
        offset |= self.imm19_12;
        offset <<= 1;
        offset |= self.imm11;
        offset <<= 10;
        offset |= self.imm10_1;
        // offset <<= 1;
        return offset;
    }
};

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
pub fn sext(u: u32, comptime bits: u5) u32 {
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
