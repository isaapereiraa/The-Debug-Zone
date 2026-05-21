--!strict
-- ConditionalGate_W3.luau · ModuleScript · ServerStorage
-- Banco de retos de flujo sobre funciones y POO para Mundo 3
-- ---------------------------------------------------------------------------

local ConditionalGate_W3 = {}

ConditionalGate_W3.CHALLENGES = {
	{
		code = "def es_positivo(n):\n    if n > 0:\n        return 'POSITIVO'\n    else:\n        return 'NO_POSITIVO'",
		variables = { n = -3 },
		correctBranch = "else",
		options = {
			ifLabel = "POSITIVO (n>0)",
			elseLabel = "NO_POSITIVO",
		},
		explanation = "-3 no es mayor que 0, entra al else.",
	},
	{
		code = "def clasificar(edad):\n    if edad >= 18:\n        return 'ADULTO'\n    else:\n        return 'MENOR'",
		variables = { edad = 21 },
		correctBranch = "if",
		options = {
			ifLabel = "ADULTO (edad>=18)",
			elseLabel = "MENOR",
		},
		explanation = "21 es mayor o igual que 18, entra al if.",
	},
	{
		code = "class Animal:\n    def hablar(self):\n        return 'SONIDO'\n\nclass Perro(Animal):\n    def hablar(self):\n        return 'GUAU'\n\np = Perro()\nresultado = p.hablar()",
		variables = { p = "Perro()" },
		correctBranch = "if",
		options = {
			ifLabel = "GUAU (Perro.hablar)",
			elseLabel = "SONIDO (Animal.hablar)",
		},
		explanation = "Perro sobreescribe hablar(), se ejecuta el metodo de la subclase.",
	},
	{
		code = "def tipo(numero):\n    if type(numero) == int:\n        return 'ENTERO'\nelif type(numero) == float:\n    return 'DECIMAL'\nelse:\n    return 'OTRO'",
		variables = { numero = 3.14 },
		correctBranch = "elif1",
		options = {
			ifLabel = "ENTERO (int)",
			elif1Label = "DECIMAL (float)",
			elseLabel = "OTRO",
		},
		explanation = "3.14 es float, no int, entra al elif.",
	},
	{
		code = "class Vehiculo:\n    def ruedas(self):\n        return 4\n\nclass Moto(Vehiculo):\n    def ruedas(self):\n        return 2\n\nv = Vehiculo()\nresultado = v.ruedas()",
		variables = { v = "Vehiculo()" },
		correctBranch = "if",
		options = {
			ifLabel = "4 (Vehiculo.ruedas)",
			elseLabel = "2 (Moto.ruedas)",
		},
		explanation = "v es instancia de Vehiculo, llama su propio metodo.",
	},
	{
		code = "def descuento(precio, membresia):\n    if membresia == 'VIP':\n        return precio * 0.8\n    else:\n        return precio",
		variables = { precio = 100, membresia = "VIP" },
		correctBranch = "if",
		options = {
			ifLabel = "precio*0.8 (VIP)",
			elseLabel = "precio (sin descuento)",
		},
		explanation = "membresia es 'VIP', entra al if y aplica 20% descuento.",
	},
	{
		code = "class Cuenta:\n    def __init__(self, saldo):\n        self.saldo = saldo\n\nc = Cuenta(500)\nresultado = c.saldo",
		variables = { saldo = 500 },
		correctBranch = "if",
		options = {
			ifLabel = "500 (asignado por __init__)",
			elseLabel = "0 (valor por defecto)",
		},
		explanation = "__init__ asigna self.saldo = 500 al crear la instancia.",
	},
	{
		code = "def comprobar(acceso, admin):\n    if acceso or admin:\n        return 'PERMITIDO'\n    else:\n        return 'DENEGADO'",
		variables = { acceso = false, admin = false },
		correctBranch = "else",
		options = {
			ifLabel = "PERMITIDO (acceso or admin)",
			elseLabel = "DENEGADO",
		},
		explanation = "False or False = False, no entra al if.",
	},
}

return ConditionalGate_W3
