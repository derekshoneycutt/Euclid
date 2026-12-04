package dynview_parse

// Preserve one fixed TeX command and its Unicode semantic output.
Tex_Math_Fixed_Symbol :: struct {
    command: string,
    text: string,
}

// Preserve one large operator's renderer family and limit policy.
Tex_Math_Large_Operator :: struct {
    command: string,
    text: string,
    family: i32,
    growth: i32,
    limits: i32,
}

// Preserve one accent command, semantic mode, and canonical spelling.
Tex_Math_Accent :: struct {
    command: string,
    mode: Tex_Accent_Mode,
    canonical: string,
}

// Return one fixed symbol together with its semantic classification.
Tex_Math_Symbol_Result :: struct {
    text: string,
    properties: Tex_Math_Glyph_Properties,
}

TEX_MATH_ACCENTS :: [?]Tex_Math_Accent{
    {
        command = "\\overline",
        mode = .Overline,
        canonical = "\\overline",
    },
    {
        command = "\\underline",
        mode = .Underline,
        canonical = "\\underline",
    },
    {
        command = "\\hat",
        mode = .Hat,
        canonical = "\\hat",
    },
    {
        command = "\\widehat",
        mode = .Hat,
        canonical = "\\hat",
    },
    {
        command = "\\tilde",
        mode = .Tilde,
        canonical = "\\tilde",
    },
    {
        command = "\\widetilde",
        mode = .Tilde,
        canonical = "\\tilde",
    },
    {
        command = "\\vec",
        mode = .Vec,
        canonical = "\\vec",
    },
    {
        command = "\\dot",
        mode = .Dot,
        canonical = "\\dot",
    },
    {
        command = "\\ddot",
        mode = .Ddot,
        canonical = "\\ddot",
    },
    {
        command = "\\bar",
        mode = .Bar,
        canonical = "\\bar",
    },
    {
        command = "\\check",
        mode = .Check,
        canonical = "\\check",
    },
    {
        command = "\\breve",
        mode = .Breve,
        canonical = "\\breve",
    },
    {
        command = "\\acute",
        mode = .Acute,
        canonical = "\\acute",
    },
    {
        command = "\\grave",
        mode = .Grave,
        canonical = "\\grave",
    },
    {
        command = "\\mathring",
        mode = .Ring,
        canonical = "\\mathring",
    },
    {
        command = "\\overbrace",
        mode = .Overbrace,
        canonical = "\\overbrace",
    },
    {
        command = "\\underbrace",
        mode = .Underbrace,
        canonical = "\\underbrace",
    },
}

TEX_MATH_FIXED_DELIMITER_COMMANDS :: [?]string{
    "\\big", "\\bigl", "\\bigr", "\\bigm", "\\Big", "\\Bigl",
    "\\Bigr", "\\Bigm", "\\bigg", "\\biggl", "\\biggr", "\\biggm",
    "\\Bigg", "\\Biggl", "\\Biggr", "\\Biggm",
}

TEX_MATH_GREEK_SYMBOLS :: [?]Tex_Math_Fixed_Symbol{
    {
        command = "\\alpha",
        text = "α",
    },
    {
        command = "\\beta",
        text = "β",
    },
    {
        command = "\\gamma",
        text = "γ",
    },
    {
        command = "\\delta",
        text = "δ",
    },
    {
        command = "\\epsilon",
        text = "ϵ",
    },
    {
        command = "\\varepsilon",
        text = "ε",
    },
    {
        command = "\\zeta",
        text = "ζ",
    },
    {
        command = "\\eta",
        text = "η",
    },
    {
        command = "\\theta",
        text = "θ",
    },
    {
        command = "\\vartheta",
        text = "ϑ",
    },
    {
        command = "\\iota",
        text = "ι",
    },
    {
        command = "\\kappa",
        text = "κ",
    },
    {
        command = "\\varkappa",
        text = "ϰ",
    },
    {
        command = "\\lambda",
        text = "λ",
    },
    {
        command = "\\mu",
        text = "μ",
    },
    {
        command = "\\nu",
        text = "ν",
    },
    {
        command = "\\xi",
        text = "ξ",
    },
    {
        command = "\\pi",
        text = "π",
    },
    {
        command = "\\rho",
        text = "ρ",
    },
    {
        command = "\\varrho",
        text = "ϱ",
    },
    {
        command = "\\sigma",
        text = "σ",
    },
    {
        command = "\\varsigma",
        text = "ς",
    },
    {
        command = "\\tau",
        text = "τ",
    },
    {
        command = "\\upsilon",
        text = "υ",
    },
    {
        command = "\\phi",
        text = "φ",
    },
    {
        command = "\\varphi",
        text = "ϕ",
    },
    {
        command = "\\chi",
        text = "χ",
    },
    {
        command = "\\psi",
        text = "ψ",
    },
    {
        command = "\\omega",
        text = "ω",
    },
    {
        command = "\\varpi",
        text = "ϖ",
    },
    {
        command = "\\digamma",
        text = "ϝ",
    },
}

TEX_MATH_BINARY_SYMBOLS :: [?]Tex_Math_Fixed_Symbol{
    {
        command = "\\pm",
        text = "±",
    },
    {
        command = "\\mp",
        text = "∓",
    },
    {
        command = "\\times",
        text = "×",
    },
    {
        command = "\\div",
        text = "÷",
    },
    {
        command = "\\cdot",
        text = "·",
    },
    {
        command = "\\ast",
        text = "∗",
    },
    {
        command = "\\star",
        text = "⋆",
    },
    {
        command = "\\bullet",
        text = "∙",
    },
    {
        command = "\\diamond",
        text = "⋄",
    },
    {
        command = "\\bigtriangleup",
        text = "△",
    },
    {
        command = "\\bigtriangledown",
        text = "▽",
    },
    {
        command = "\\triangleleft",
        text = "◁",
    },
    {
        command = "\\triangleright",
        text = "▷",
    },
    {
        command = "\\lhd",
        text = "⊲",
    },
    {
        command = "\\rhd",
        text = "⊳",
    },
    {
        command = "\\unlhd",
        text = "⊴",
    },
    {
        command = "\\unrhd",
        text = "⊵",
    },
    {
        command = "\\oplus",
        text = "⊕",
    },
    {
        command = "\\ominus",
        text = "⊖",
    },
    {
        command = "\\otimes",
        text = "⊗",
    },
    {
        command = "\\oslash",
        text = "⊘",
    },
    {
        command = "\\odot",
        text = "⊙",
    },
    {
        command = "\\bigcirc",
        text = "○",
    },
    {
        command = "\\dagger",
        text = "†",
    },
    {
        command = "\\ddagger",
        text = "‡",
    },
    {
        command = "\\amalg",
        text = "⨿",
    },
    {
        command = "\\wr",
        text = "≀",
    },
    {
        command = "\\setminus",
        text = "∖",
    },
    {
        command = "\\sqcap",
        text = "⊓",
    },
    {
        command = "\\sqcup",
        text = "⊔",
    },
    {
        command = "\\uplus",
        text = "⊎",
    },
    {
        command = "\\land",
        text = "∧",
    },
    {
        command = "\\lor",
        text = "∨",
    },
    {
        command = "\\wedge",
        text = "∧",
    },
    {
        command = "\\vee",
        text = "∨",
    },
    {
        command = "\\cup",
        text = "∪",
    },
    {
        command = "\\cap",
        text = "∩",
    },
    {
        command = "\\circ",
        text = "∘",
    },
    {
        command = "\\rtimes",
        text = "⋊",
    },
}

TEX_MATH_RELATION_SYMBOLS :: [?]Tex_Math_Fixed_Symbol{
    {
        command = "\\in",
        text = "∈",
    },
    {
        command = "\\notin",
        text = "∉",
    },
    {
        command = "\\ni",
        text = "∋",
    },
    {
        command = "\\owns",
        text = "∋",
    },
    {
        command = "\\notni",
        text = "∌",
    },
    {
        command = "\\subset",
        text = "⊂",
    },
    {
        command = "\\subseteq",
        text = "⊆",
    },
    {
        command = "\\subsetneq",
        text = "⊊",
    },
    {
        command = "\\nsubseteq",
        text = "⊈",
    },
    {
        command = "\\supset",
        text = "⊃",
    },
    {
        command = "\\supseteq",
        text = "⊇",
    },
    {
        command = "\\supsetneq",
        text = "⊋",
    },
    {
        command = "\\nsupseteq",
        text = "⊉",
    },
    {
        command = "\\sqsubset",
        text = "⊏",
    },
    {
        command = "\\sqsubseteq",
        text = "⊑",
    },
    {
        command = "\\sqsupset",
        text = "⊐",
    },
    {
        command = "\\sqsupseteq",
        text = "⊒",
    },
    {
        command = "\\to",
        text = "→",
    },
    {
        command = "\\rightarrow",
        text = "→",
    },
    {
        command = "\\leftarrow",
        text = "←",
    },
    {
        command = "\\leftrightarrow",
        text = "↔",
    },
    {
        command = "\\uparrow",
        text = "↑",
    },
    {
        command = "\\downarrow",
        text = "↓",
    },
    {
        command = "\\updownarrow",
        text = "↕",
    },
    {
        command = "\\Rightarrow",
        text = "⇒",
    },
    {
        command = "\\Leftarrow",
        text = "⇐",
    },
    {
        command = "\\iff",
        text = "⇔",
    },
    {
        command = "\\Leftrightarrow",
        text = "⇔",
    },
    {
        command = "\\Uparrow",
        text = "⇑",
    },
    {
        command = "\\Downarrow",
        text = "⇓",
    },
    {
        command = "\\Updownarrow",
        text = "⇕",
    },
    {
        command = "\\longleftarrow",
        text = "⟵",
    },
    {
        command = "\\longrightarrow",
        text = "⟶",
    },
    {
        command = "\\longleftrightarrow",
        text = "⟷",
    },
    {
        command = "\\Longleftarrow",
        text = "⟸",
    },
    {
        command = "\\Longrightarrow",
        text = "⟹",
    },
    {
        command = "\\Longleftrightarrow",
        text = "⟺",
    },
    {
        command = "\\hookleftarrow",
        text = "↩",
    },
    {
        command = "\\hookrightarrow",
        text = "↪",
    },
    {
        command = "\\nearrow",
        text = "↗",
    },
    {
        command = "\\searrow",
        text = "↘",
    },
    {
        command = "\\swarrow",
        text = "↙",
    },
    {
        command = "\\nwarrow",
        text = "↖",
    },
    {
        command = "\\leftharpoonup",
        text = "↼",
    },
    {
        command = "\\leftharpoondown",
        text = "↽",
    },
    {
        command = "\\rightharpoonup",
        text = "⇀",
    },
    {
        command = "\\rightharpoondown",
        text = "⇁",
    },
    {
        command = "\\rightleftharpoons",
        text = "⇌",
    },
    {
        command = "\\leftrightharpoons",
        text = "⇋",
    },
    {
        command = "\\leadsto",
        text = "⇝",
    },
    {
        command = "\\mapsto",
        text = "↦",
    },
    {
        command = "\\leq",
        text = "≤",
    },
    {
        command = "\\le",
        text = "≤",
    },
    {
        command = "\\ge",
        text = "≥",
    },
    {
        command = "\\geq",
        text = "≥",
    },
    {
        command = "\\ll",
        text = "≪",
    },
    {
        command = "\\gg",
        text = "≫",
    },
    {
        command = "\\ne",
        text = "≠",
    },
    {
        command = "\\neq",
        text = "≠",
    },
    {
        command = "\\approx",
        text = "≈",
    },
    {
        command = "\\equiv",
        text = "≡",
    },
    {
        command = "\\propto",
        text = "∝",
    },
    {
        command = "\\prec",
        text = "≺",
    },
    {
        command = "\\succ",
        text = "≻",
    },
    {
        command = "\\preceq",
        text = "≼",
    },
    {
        command = "\\succeq",
        text = "≽",
    },
    {
        command = "\\sim",
        text = "∼",
    },
    {
        command = "\\simeq",
        text = "≃",
    },
    {
        command = "\\cong",
        text = "≅",
    },
    {
        command = "\\asymp",
        text = "≍",
    },
    {
        command = "\\doteq",
        text = "≐",
    },
    {
        command = "\\parallel",
        text = "∥",
    },
    {
        command = "\\nparallel",
        text = "∦",
    },
    {
        command = "\\mid",
        text = "∣",
    },
    {
        command = "\\nmid",
        text = "∤",
    },
    {
        command = "\\perp",
        text = "⊥",
    },
    {
        command = "\\models",
        text = "⊨",
    },
    {
        command = "\\vdash",
        text = "⊢",
    },
    {
        command = "\\dashv",
        text = "⊣",
    },
    {
        command = "\\bowtie",
        text = "⋈",
    },
    {
        command = "\\smile",
        text = "⌣",
    },
    {
        command = "\\frown",
        text = "⌢",
    },
    {
        command = "\\therefore",
        text = "∴",
    },
    {
        command = "\\because",
        text = "∵",
    },
}

TEX_MATH_OPEN_SYMBOLS :: [?]Tex_Math_Fixed_Symbol{
    {
        command = "\\lceil",
        text = "⌈",
    },
    {
        command = "\\lfloor",
        text = "⌊",
    },
    {
        command = "\\lvert",
        text = "|",
    },
    {
        command = "\\lVert",
        text = "‖",
    },
    {
        command = "\\{",
        text = "{",
    },
}

TEX_MATH_CLOSE_SYMBOLS :: [?]Tex_Math_Fixed_Symbol{
    {
        command = "\\rceil",
        text = "⌉",
    },
    {
        command = "\\rfloor",
        text = "⌋",
    },
    {
        command = "\\rvert",
        text = "|",
    },
    {
        command = "\\rVert",
        text = "‖",
    },
    {
        command = "\\}",
        text = "}",
    },
}

TEX_MATH_ORDINARY_SYMBOLS :: [?]Tex_Math_Fixed_Symbol{
    {
        command = "\\Gamma",
        text = "Γ",
    },
    {
        command = "\\Delta",
        text = "Δ",
    },
    {
        command = "\\Theta",
        text = "Θ",
    },
    {
        command = "\\Lambda",
        text = "Λ",
    },
    {
        command = "\\Xi",
        text = "Ξ",
    },
    {
        command = "\\Pi",
        text = "Π",
    },
    {
        command = "\\Sigma",
        text = "Σ",
    },
    {
        command = "\\Upsilon",
        text = "Υ",
    },
    {
        command = "\\Phi",
        text = "Φ",
    },
    {
        command = "\\Psi",
        text = "Ψ",
    },
    {
        command = "\\Omega",
        text = "Ω",
    },
    {
        command = "\\aleph",
        text = "ℵ",
    },
    {
        command = "\\beth",
        text = "ℶ",
    },
    {
        command = "\\gimel",
        text = "ℷ",
    },
    {
        command = "\\daleth",
        text = "ℸ",
    },
    {
        command = "\\infty",
        text = "∞",
    },
    {
        command = "\\partial",
        text = "∂",
    },
    {
        command = "\\nabla",
        text = "∇",
    },
    {
        command = "\\forall",
        text = "∀",
    },
    {
        command = "\\exists",
        text = "∃",
    },
    {
        command = "\\nexists",
        text = "∄",
    },
    {
        command = "\\neg",
        text = "¬",
    },
    {
        command = "\\emptyset",
        text = "∅",
    },
    {
        command = "\\varnothing",
        text = "∅",
    },
    {
        command = "\\complement",
        text = "∁",
    },
    {
        command = "\\top",
        text = "⊤",
    },
    {
        command = "\\bot",
        text = "⊥",
    },
    {
        command = "\\dots",
        text = "…",
    },
    {
        command = "\\ldots",
        text = "…",
    },
    {
        command = "\\cdots",
        text = "⋯",
    },
    {
        command = "\\vdots",
        text = "⋮",
    },
    {
        command = "\\ddots",
        text = "⋱",
    },
    {
        command = "\\prime",
        text = "′",
    },
    {
        command = "\\hbar",
        text = "ℏ",
    },
    {
        command = "\\ell",
        text = "ℓ",
    },
    {
        command = "\\Re",
        text = "ℜ",
    },
    {
        command = "\\Im",
        text = "ℑ",
    },
    {
        command = "\\wp",
        text = "℘",
    },
    {
        command = "\\angle",
        text = "∠",
    },
    {
        command = "\\measuredangle",
        text = "∡",
    },
    {
        command = "\\sphericalangle",
        text = "∢",
    },
    {
        command = "\\triangle",
        text = "△",
    },
    {
        command = "\\Box",
        text = "□",
    },
    {
        command = "\\square",
        text = "□",
    },
    {
        command = "\\Diamond",
        text = "◇",
    },
    {
        command = "\\lozenge",
        text = "◊",
    },
    {
        command = "\\clubsuit",
        text = "♣",
    },
    {
        command = "\\diamondsuit",
        text = "♢",
    },
    {
        command = "\\heartsuit",
        text = "♡",
    },
    {
        command = "\\spadesuit",
        text = "♠",
    },
    {
        command = "\\flat",
        text = "♭",
    },
    {
        command = "\\natural",
        text = "♮",
    },
    {
        command = "\\sharp",
        text = "♯",
    },
    {
        command = "\\checkmark",
        text = "✓",
    },
    {
        command = "\\mho",
        text = "℧",
    },
    {
        command = "\\degree",
        text = "°",
    },
    {
        command = "\\surd",
        text = "√",
    },
    {
        command = "\\vert",
        text = "|",
    },
    {
        command = "\\|",
        text = "‖",
    },
    {
        command = "\\Vert",
        text = "‖",
    },
    {
        command = "\\backslash",
        text = "∖",
    },
}

TEX_MATH_TEXT_OPERATORS :: [?]string{
    "\\arccos",
    "\\arcsin",
    "\\arctan",
    "\\arg",
    "\\cos",
    "\\csc",
    "\\cot",
    "\\coth",
    "\\deg",
    "\\det",
    "\\dim",
    "\\exp",
    "\\gcd",
    "\\hom",
    "\\inf",
    "\\ker",
    "\\lg",
    "\\liminf",
    "\\limsup",
    "\\ln",
    "\\log",
    "\\max",
    "\\min",
    "\\Pr",
    "\\sec",
    "\\sin",
    "\\sinh",
    "\\sup",
    "\\tan",
    "\\tanh",
}

TEX_MATH_LARGE_OPERATORS :: [?]Tex_Math_Large_Operator{
    {
        command = "\\sum",
        text = "∑",
        family = 1,
        growth = 1,
        limits = 2,
    },
    {
        command = "\\prod",
        text = "∏",
        family = 2,
        growth = 1,
        limits = 2,
    },
    {
        command = "\\coprod",
        text = "∐",
        family = 2,
        growth = 1,
        limits = 2,
    },
    {
        command = "\\int",
        text = "∫",
        family = 3,
        growth = 1,
        limits = 1,
    },
    {
        command = "\\oint",
        text = "∮",
        family = 3,
        growth = 1,
        limits = 1,
    },
    {
        command = "\\iint",
        text = "∬",
        family = 3,
        growth = 1,
        limits = 1,
    },
    {
        command = "\\iiint",
        text = "∭",
        family = 3,
        growth = 1,
        limits = 1,
    },
    {
        command = "\\bigcup",
        text = "⋃",
        family = 5,
        growth = 1,
        limits = 2,
    },
    {
        command = "\\bigcap",
        text = "⋂",
        family = 5,
        growth = 1,
        limits = 2,
    },
    {
        command = "\\bigvee",
        text = "⋁",
        family = 5,
        growth = 1,
        limits = 2,
    },
    {
        command = "\\bigwedge",
        text = "⋀",
        family = 5,
        growth = 1,
        limits = 2,
    },
    {
        command = "\\bigsqcup",
        text = "⨆",
        family = 5,
        growth = 1,
        limits = 2,
    },
    {
        command = "\\biguplus",
        text = "⨄",
        family = 5,
        growth = 1,
        limits = 2,
    },
    {
        command = "\\bigoplus",
        text = "⨁",
        family = 5,
        growth = 1,
        limits = 2,
    },
    {
        command = "\\bigotimes",
        text = "⨂",
        family = 5,
        growth = 1,
        limits = 2,
    },
    {
        command = "\\bigodot",
        text = "⨀",
        family = 5,
        growth = 1,
        limits = 2,
    },
    {
        command = "\\lim",
        text = "lim",
        family = 4,
        growth = 0,
        limits = 2,
    },
}

//   Resolve one historical accent command.
tex_math_registry_accent :: proc(command: string) -> (Tex_Math_Accent, bool) {
    for accent in TEX_MATH_ACCENTS {
        if accent.command == command {
            return accent, true
        }
    }
    return {}, false
}

//   Return whether one command selects a fixed-size delimiter.
tex_math_registry_is_fixed_delimiter :: proc(command: string) -> bool {
    for candidate in TEX_MATH_FIXED_DELIMITER_COMMANDS {
        if candidate == command {
            return true
        }
    }
    return false
}

//   Resolve the complete frozen fixed-command registry with exact semantics.
tex_math_registry_fixed_symbol :: proc(
    command: string) -> (Tex_Math_Symbol_Result, bool) {
    if result, ok := tex_math_registry_find_symbol(
        command, TEX_MATH_GREEK_SYMBOLS, .Math_Italic, .Ord); ok {
        return result, true
    }
    if result, ok := tex_math_registry_find_symbol(
        command, TEX_MATH_BINARY_SYMBOLS, .Math_Upright, .Bin); ok {
        return result, true
    }
    if result, ok := tex_math_registry_find_symbol(
        command, TEX_MATH_RELATION_SYMBOLS, .Math_Upright, .Rel); ok {
        return result, true
    }
    if result, ok := tex_math_registry_find_symbol(
        command, TEX_MATH_OPEN_SYMBOLS, .Math_Upright, .Open); ok {
        return result, true
    }
    if result, ok := tex_math_registry_find_symbol(
        command, TEX_MATH_CLOSE_SYMBOLS, .Math_Upright, .Close); ok {
        return result, true
    }
    if result, ok := tex_math_registry_find_symbol(
        command, TEX_MATH_ORDINARY_SYMBOLS, .Math_Upright, .Ord); ok {
        return result, true
    }
    return {}, false
}

// Search one fixed-symbol family and attach its shared semantic properties.
tex_math_registry_find_symbol :: proc(
    command: string,
    entries: $T,
    role: Tex_Math_Style_Role,
    atom_class: Tex_Math_Atom_Class) -> (Tex_Math_Symbol_Result, bool) {

    for entry in entries {
        if entry.command == command {
            return {
                text = entry.text,
                properties = {
                    role = role,
                    atom_class = atom_class,
                },
            }, true
        }
    }
    return {}, false
}

//   Resolve one frozen text operator without retaining the source slash.
tex_math_registry_text_operator :: proc(command: string) -> (string, bool) {
    for candidate in TEX_MATH_TEXT_OPERATORS {
        if candidate == command {
            return command[1:], true
        }
    }
    return "", false
}

//   Resolve one frozen large operator and its display policy.
tex_math_registry_large_operator :: proc(
    command: string) -> (Tex_Math_Large_Operator, bool) {
    for operator in TEX_MATH_LARGE_OPERATORS {
        if operator.command == command {
            return operator, true
        }
    }
    return {}, false
}
