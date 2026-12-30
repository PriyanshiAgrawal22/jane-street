"""Two-pass assembler for the 256-word protocol engine.

ISA Version 2:
    OUT_SHIFT
    IN_SHIFT
    DEC_JNZ
    DIR_SHIFT

All existing assembler-generated encodings are preserved.
"""

import argparse
from pathlib import Path
import re


# =============================================
# INSTRUCTION SET
# =============================================

ISA = {

    "NOP": (0, ()),

    "SET": (1, ("pin", "bit")),

    "DIR": (2, ("pin", "bit")),
    "DIR_REG": (2, ("pin", "reg_src")),
    "DIR_SHIFT": (2, ("pin", "reg_src")),

    "MOV": (3, ("reg", "byte")),

    "OUT": (4, ("reg", "out_pin")),
    "OUT_SHIFT": (4, ("reg", "out_pin")),

    "IN": (5, ("reg", "out_pin")),
    "IN_SHIFT": (5, ("reg", "out_pin")),

    "SHIFT": (6, ("reg", "direction")),

    "WAIT": (7, ()),

    "JMP": (8, ("addr",)),

    "JNZ": (9, ("reg", "addr")),

    "DEC": (10, ("reg",)),
    "DEC_JNZ": (10, ("reg", "addr")),

    "ADD": (11, ("reg", "reg_src")),

    "TIMER": (12, ("byte",)),
    "TIMER_LO": (12, ("byte",)),
    "TIMER_HI": (12, ("byte",)),

    "JMP_PIN": (13, ("pin", "addr")),

    "LOAD": (14, ("reg", "reg_src")),
    "LOAD_HI": (14, ("reg", "reg_src")),
    "STORE": (14, ("reg", "reg_src")),
    "STORE_HI": (14, ("reg", "reg_src")),
    "HALT": (15, ()),

}


# =============================================
# OPERAND ENCODING
# =============================================

def operand(kind, token, labels):

    # Destination register or GPIO operand
    if kind in ("reg", "pin"):

        pattern = (
            r"R[0-3]"
            if kind == "reg"
            else r"GPIO[0-7]"
        )

        if not re.fullmatch(pattern, token):
            raise ValueError(
                f"invalid {kind} {token}"
            )

        return int(token[-1]) << 8

    # Source register
    if kind == "reg_src":

        if not re.fullmatch(r"R[0-3]", token):
            raise ValueError(
                f"invalid source register {token}"
            )

        return int(token[-1])

    # GPIO encoded in immediate field
    if kind == "out_pin":

        if not re.fullmatch(r"GPIO[0-7]", token):
            raise ValueError(
                f"invalid GPIO pin {token}"
            )

        return int(token[-1])

    # Shift direction
    if kind == "direction":

        if token not in ("LEFT", "RIGHT"):
            raise ValueError(
                "direction must be LEFT or RIGHT"
            )

        return int(token == "RIGHT")

    # Resolve jump labels
    if kind == "addr" and token in labels:
        return labels[token]

    # Validate numeric operands
    if not re.fullmatch(
        r"[0-9]+|0X[0-9A-F]+|0B[01]+",
        token
    ):
        raise ValueError(
            f"invalid {kind} or unknown label {token}"
        )

    value = int(
        token,
        0 if token.startswith(("0X", "0B")) else 10
    )

    limit = {
        "byte": 255,
        "bit": 1,
        "addr": 255
    }[kind]

    if value > limit:
        raise ValueError(
            f"{kind} must be in 0..{limit}"
        )

    return value


# =============================================
# TWO-PASS ASSEMBLER
# =============================================

def assemble(source):

    labels = {}
    instructions = []

    # -----------------------------------------
    # PASS 1: Parse instructions and labels
    # -----------------------------------------

    for line, raw in enumerate(
        source.splitlines(), 1
    ):

        # Remove comments
        code = re.split(
            r";|#|//", raw, 1
        )[0].strip().upper()

        # Extract labels
        if ":" in code:

            name, code = map(
                str.strip,
                code.split(":", 1)
            )

            if (
                not re.fullmatch(
                    r"[A-Z_][A-Z_0-9]*",
                    name
                )
                or name in labels
            ):
                raise ValueError(
                    f"line {line}: "
                    f"invalid or duplicate label {name}"
                )

            if len(instructions) >= 256:
                raise ValueError(
                    f"line {line}: label outside memory"
                )

            labels[name] = len(instructions)

        # Store instruction
        if code:

            if len(instructions) >= 256:
                raise ValueError(
                    f"line {line}: "
                    "program exceeds 256 words"
                )

            instructions.append((line, code))

    if not instructions:
        raise ValueError("empty program")

    # -----------------------------------------
    # PASS 2: Generate machine instructions
    # -----------------------------------------

    words = []

    for line, code in instructions:

        op, *tail = code.split(maxsplit=1)

        if op not in ISA:
            raise ValueError(
                f"line {line}: "
                f"unsupported instruction {op}"
            )

        opcode, kinds = ISA[op]

        args = (
            [s.strip() for s in tail[0].split(",")]
            if tail
            else []
        )

        if len(args) != len(kinds):
            raise ValueError(
                f"line {line}: "
                f"{op} expects {len(kinds)} operands"
            )

        # Base opcode in bits 15:12
        word = opcode << 12

        # -------------------------------------
        # Extended instructions
        # -------------------------------------

        if op in (
            "DIR_REG",
            "DIR_SHIFT",
            "OUT_SHIFT",
            "IN_SHIFT",
            "DEC_JNZ"
        ):

            # Set operand bit 3
            word |= 1 << 11

        # DIR_SHIFT uses immediate bit 7
        if op == "DIR_SHIFT":
            word |= 1 << 7

        # Data memory: operand[3] = write, operand[2] = high byte.
        if op in ("STORE", "STORE_HI"):
            word |= 1 << 11
        if op in ("LOAD_HI", "STORE_HI"):
            word |= 1 << 10

        # Timer extensions
        if op == "TIMER_LO":
            word |= 1 << 8

        elif op == "TIMER_HI":
            word |= 2 << 8

        # Encode instruction operands
        for kind, arg in zip(kinds, args):

            try:
                word |= operand(
                    kind,
                    arg,
                    labels
                )

            except ValueError as exc:
                raise ValueError(
                    f"line {line}: {exc}"
                ) from exc

        words.append(word)

    return words


# =============================================
# ASSEMBLE FILE
# =============================================

def assemble_file(source, output=None):

    source = Path(source)

    dest = (
        Path(output)
        if output
        else source.with_suffix(".hex")
    )

    if source.resolve() == dest.resolve():
        raise ValueError(
            "output would overwrite source"
        )

    words = assemble(
        source.read_text(
            encoding="utf-8-sig"
        )
    )

    dest.write_text(
        "".join(
            f"{word:04X}\n"
            for word in words
        ),
        encoding="ascii"
    )

    return dest


# =============================================
# COMMAND-LINE INTERFACE
# =============================================

if __name__ == "__main__":

    parser = argparse.ArgumentParser(
        description=__doc__
    )

    parser.add_argument(
        "source",
        type=Path
    )

    parser.add_argument(
        "-o",
        "--output",
        type=Path
    )

    args = parser.parse_args()

    try:

        print(
            assemble_file(
                args.source,
                args.output
            )
        )

    except (ValueError, OSError) as error:

        parser.error(str(error))
