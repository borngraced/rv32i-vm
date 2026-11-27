pub const MEMORY_SIZE = 1 << 32;
pub const MEMORY_TYPE = [MEMORY_SIZE]u8;
pub const SP = 2; // STACK POINTER REGISTER
pub const LR = 1; // LINK REGISTER
pub const ZR = 0; // ZERO REGISTER
pub const AddressU32 = u32;
pub const AddressU16 = u32;
pub const Instruction = union(enum) {
    Standard: u32,
    Compressed: u16,
};
pub const PcAddrFormat = enum { Standard, Compressed };
pub const R = enum(u5) {
    X0 = 0,
    X1,
    X2,
    X3,
    X4,
    X5,
    X6,
    X7,
    X8,
    X9,
    X10,
    X11,
    X12,
    X13,
    X14,
    X15,
    X16,
    X17,
    X18,
    X19,
    X20,
    X21,
    X22,
    X23,
    X24,
    X25,
    X26,
    X27,
    X28,
    X29,
    X30,
    X31,

    const Self = @This();
    pub fn isZero(self: Self) bool {
        return self == R.X0;
    }
    pub fn print(self: Self) void {
        switch (self) {
            0 => {
                print("zero", .{});
            },
            1 => {
                print("ra", .{});
            },
            2 => {
                print("sp", .{});
            },
            3 => {
                print("gp", .{});
            },
            4 => {
                print("tp", .{});
            },
            5 => {
                print("t0", .{});
            },
            6 => {
                print("t1", .{});
            },
            7 => {
                print("t2", .{});
            },
            8 => {
                print("s0", .{});
            },
            9 => {
                print("s1", .{});
            },
            10 => {
                print("a0", .{});
            },
            11 => {
                print("a1", .{});
            },
            12 => {
                print("a2", .{});
            },
            13 => {
                print("a3", .{});
            },
            14 => {
                print("a4", .{});
            },
            15 => {
                print("a5", .{});
            },
            16 => {
                print("a6", .{});
            },
            17 => {
                print("a7", .{});
            },
            18 => {
                print("s2", .{});
            },
            19 => {
                print("s3", .{});
            },
            20 => {
                print("s4", .{});
            },
            21 => {
                print("s5", .{});
            },
            22 => {
                print("s6", .{});
            },
            23 => {
                print("s7", .{});
            },
            24 => {
                print("s8", .{});
            },
            25 => {
                print("s9", .{});
            },
            26 => {
                print("s10", .{});
            },
            27 => {
                print("s11", .{});
            },
            28 => {
                print("t3", .{});
            },
            29 => {
                print("t4", .{});
            },
            30 => {
                print("t5", .{});
            },
            31 => {
                print("t6", .{});
            },
        }
    }
};

pub const IFormat = enum(usize) {
    Rtype = 0x33,
    Immtype = 0x13,
    Itype = 0x3,
    Stype = 0x23,
    Btype = 0x63,
    Utype = 0x37, // 0110111
    Jtype = 0x6F,
    JRtype = 0x67,
    System = 0x73, // 1110011
    AUIPC = 0x17, // 0010111
};
