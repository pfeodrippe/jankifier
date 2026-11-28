// What bomsom.synth compiles a synth's data with: each UGen class's server name, rates,
// arguments (each one's default, and which of the server's inputs it becomes, or its role), and
// outputs, found by building it in a SynthDef, sclang being where UGens are defined. Each argument
// is given a number of its own, and the inputs the server would get are read back: an argument
// whose number is in input 3 becomes input 3. mul and add (a MulAdd after it, not inputs) are
// left at 1 and 0, numChannels is tried at 1 and 2 (the outputs it gives), an array argument
// (Out's channelsArray) is spread over the inputs from its place. A class that builds other UGens
// than itself (a pseudo-UGen) isn't one the server has, and isn't written.
//
// ~bomsomSpecsPath is the EDN file to write. Run by bomsom/dev/write_specs.jank.
(
var esc = { |s| s.asString.replace("\\", "\\\\").replace("\"", "\\\"") };
var num = { |x| if(x.isNumber) { x.asFloat.asString } { "nil" } };
var rateName = (ar: "audio", kr: "control", ir: "scalar", dr: "demand");
var skip = [Control, AudioControl, TrigControl, LagControl, BinaryOpUGen, UnaryOpUGen, MulAdd,
	OutputProxy, Sum3, Sum4];
// What building it returned, and the UGens the SynthDef has (Out returns 0, not itself).
// `values` is the arguments, or a function making them (UGens among them are made in the
// SynthDef being built, not before).
var build = { |cls, sel, values|
	var result = nil, def = nil;
	try {
		def = SynthDef(\bomsomProbe, { result = cls.perform(sel, *(values.value)) });
	} { def = nil };
	// (Only a SynthDef that was built counts: one whose inputs sclang refused at the end had
	// already returned its UGen.)
	if(def.notNil) { [result, def.children.asArray] } { [nil, []] }
};
var ugenOf = { |built, cls|
	var result = built[0];
	var found = case
	{ result.isKindOf(OutputProxy) } { result.source }
	{ result.isKindOf(UGen) } { result }
	{ result.isArray and: { result.size > 0 } and: { result[0].isKindOf(OutputProxy) } } { result[0].source }
	{ true } { nil };
	if(found.notNil and: { found.class == cls }) { found } { built[1].detect { |u| u.class == cls } }
};
var entries = List.new;
var classes = UGen.allSubclasses.reject({ |c| skip.includes(c) }).sort({ |a, b| a.name < b.name });
var ops;

classes.do { |cls|
	[\ar, \kr, \ir, \dr].do { |sel|
		var m = cls.class.findRespondingMethodFor(sel);
		if(m.notNil and: { m.ownerClass != UGen.class } and: { m.ownerClass != Object.class }) {
			var names = m.argNames.asArray.drop(1);
			var defaults = m.prototypeFrame.asArray.drop(1);
			var values = names.collect { |name, i|
				case
				{ name == \mul } { 1 }
				{ name == \add } { 0 }
				{ name == \numChannels } { 1 }
				{ name == \channelsArray } { [5000.5] }
				{ true } { 1000.25 + i }
			};
			// The numbers, as compared with the inputs read back.
			var raw = values.collect { |v| if(v.isArray) { 5000.5 } { v } };
			var ugen = ugenOf.(build.(cls, sel, values), cls);
			// A UGen that takes only audio-rate inputs (Out.ar) refuses numbers: tried again with
			// each number given at audio rate (DC.ar), what sclang makes of one where it must be.
			// Then each argument given its number again where the UGen takes it so: only those
			// that must be at audio rate stay DC.ar.
			if(ugen.isNil and: { sel == \ar }) {
				var plain = values;
				var audio = Set.newFrom(names.collect({ |name, i| i }).reject { |i| [\mul, \add, \numChannels].includes(names[i]) });
				var making = { |audio|
					{
						names.collect { |name, i|
							case
							{ audio.includes(i).not } { plain[i] }
							{ name == \channelsArray } { [DC.ar(5000.5)] }
							{ true } { DC.ar(raw[i]) }
						}
					}
				};
				if(ugenOf.(build.(cls, sel, making.(audio)), cls).notNil) {
					audio.copy.do { |i|
						var fewer = audio.copy;
						fewer.remove(i);
						if(ugenOf.(build.(cls, sel, making.(fewer)), cls).notNil) { audio = fewer };
					};
					values = making.(audio);
					ugen = ugenOf.(build.(cls, sel, values), cls);
				};
			};
			if(ugen.notNil and: { ugen.class == cls }) {
				var inputs = ugen.inputs.asArray;
				var outputs = ugen.numOutputs;
				var outputsArg = nil;
				var supported = true;
				var argText, inputText;
				if(names.includes(\numChannels)) {
					var two = ugenOf.(build.(cls, sel, { values.value.collect { |v, i| if(names[i] == \numChannels) { 2 } { v } } }), cls);
					if(two.notNil and: { two.numOutputs != outputs }) { outputsArg = "numChannels" };
				};
				// The server's inputs: each an argument's, the array's, or a constant of the class's.
				inputText = inputs.collect { |input, j|
					var i = raw.detectIndex { |v| v.isNumber and: { input.isNumber } and: { v == input } };
					// An argument that must be at audio rate: a number given becomes DC.ar(it) (a
					// control-rate signal K2A.ar(it)), whose input is the number.
					var source = if(input.isKindOf(OutputProxy)) { input.source } { input };
					var wrapped = if(source.isKindOf(UGen) and: { [DC, K2A].includes(source.class) }) {
						raw.detectIndex { |v| v.isNumber and: { source.inputs.asArray.includes(v) } }
					};
					var spread = source.isKindOf(UGen) and: { [DC, K2A].includes(source.class) }
						and: { source.inputs.asArray.includes(5000.5) };
					case
					{ i.notNil } { "[:arg \"" ++ esc.(names[i]) ++ "\"]" }
					{ spread } { "[:audio-array \"channelsArray\"]" }
					{ wrapped.notNil } { "[:audio-arg \"" ++ esc.(names[wrapped]) ++ "\"]" }
					{ input.isNumber and: { input == 5000.5 } } { "[:array \"channelsArray\"]" }
					{ input.isNumber } { "[:const " ++ num.(input) ++ "]" }
					{ true } { supported = false; "[:other]" }
				};
				argText = names.collect { |name, i|
					var d = defaults[i];
					var role = case
					{ name == \mul } { ":mul" }
					{ name == \add } { ":add" }
					{ name.asString == outputsArg } { ":outputs" }
					{ inputText.any { |t| t == ("[:arg \"" ++ esc.(name) ++ "\"]") } } { ":input" }
					{ inputText.any { |t| t == ("[:audio-arg \"" ++ esc.(name) ++ "\"]") } } { ":input" }
					{ name == \channelsArray } { ":array" }
					{ true } { ":unused" };
					"{:name \"" ++ esc.(name) ++ "\" :default " ++ num.(d) ++ " :role " ++ role ++ "}"
				};
				entries.add("{:class \"" ++ esc.(cls.name) ++ "\" :name \"" ++ esc.(ugen.name) ++ "\" :rate :"
					++ rateName[sel] ++ " :server-rate :" ++ ugen.rate ++ " :outputs " ++ outputs
					++ (if(outputsArg.notNil) { " :outputs-arg \"" ++ outputsArg ++ "\"" } { "" })
					++ (if(supported) { "" } { " :unsupported true" })
					++ "\n  :args [" ++ argText.join(" ") ++ "]\n  :inputs [" ++ inputText.join(" ") ++ "]}");
			};
		};
	};
};

// The operators' indexes, the server's BinaryOpUGen and UnaryOpUGen take them.
ops = "{:binary {" ++ ['+', '-', '*', '/', 'div', 'mod', 'pow', 'min', 'max', '<', '>', '<=', '>=', '==', '!=',
	'round', 'trunc', 'atan2', 'hypot', 'ring1', 'absdif', 'clip2', 'wrap2', 'fold2', 'thresh', 'amclip', 'scaleneg']
	.collect({ |op| "\"" ++ esc.(op) ++ "\" " ++ op.specialIndex }).join(" ")
	++ "} :unary {" ++ ['neg', 'abs', 'ceil', 'floor', 'frac', 'sign', 'squared', 'cubed', 'sqrt', 'exp',
	'reciprocal', 'midicps', 'cpsmidi', 'midiratio', 'ratiomidi', 'dbamp', 'ampdb', 'log', 'log2', 'log10',
	'sin', 'cos', 'tan', 'asin', 'acos', 'atan', 'sinh', 'cosh', 'tanh', 'distort', 'softclip']
	.collect({ |op| "\"" ++ esc.(op) ++ "\" " ++ op.specialIndex }).join(" ") ++ "}}";

File.use(~bomsomSpecsPath, "w", { |f|
	f.write(";; Written by bomsom/dev/write_specs.jank (sclang " ++ Main.version ++ "): each UGen class's\n");
	f.write(";; server name, rate, arguments and outputs, and the operators' indexes.\n");
	f.write("{:operators " ++ ops ++ "\n :ugens [\n" ++ entries.join("\n") ++ "]}\n");
});
entries.size
)
