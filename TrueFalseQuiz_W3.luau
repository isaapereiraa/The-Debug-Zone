--!strict
-- TrueFalseQuiz_W3.luau · ModuleScript · ServerStorage
-- Banco de preguntas V/F sobre funciones y POO para Mundo 3
-- ---------------------------------------------------------------------------

local TrueFalseQuiz_W3 = {}

TrueFalseQuiz_W3.CONCEPT = "funciones, clases, herencia y programacion orientada a objetos en Python"

TrueFalseQuiz_W3.AI_PROMPT = "Genera preguntas de verdadero o falso sobre funciones (def, parametros, return, lambda), clases (__init__, self, metodos, atributos), herencia (super, override) y polimorfismo en Python."

TrueFalseQuiz_W3.FALLBACK_QUESTIONS = {
	{ statement = 'En Python, "def suma(a, b):" define una funcion que recibe dos parametros.', answer = true, explanation = 'def define funciones y los parentesis contienen los parametros.' },
	{ statement = 'Una funcion en Python siempre debe tener un return para devolver un valor.', answer = false, explanation = 'Si no hay return, la funcion devuelve None automaticamente.' },
	{ statement = 'El parametro "self" en un metodo se pasa automaticamente al llamarlo desde un objeto.', answer = true, explanation = 'Python pasa la instancia automaticamente como primer argumento de metodos.' },
	{ statement = '"__init__" es un destructor que se ejecuta al eliminar un objeto.', answer = false, explanation = '__init__ es el constructor. Se ejecuta al crear el objeto con NombreClase().' },
	{ statement = 'En Python, una clase puede heredar de multiples clases padre simultaneamente.', answer = true, explanation = 'Python soporta herencia multiple: class Hija(A, B): hereda de A y B.' },
	{ statement = '"super().__init__()" llama al constructor de la clase padre desde la clase hija.', answer = true, explanation = 'super() devuelve un proxy que delega llamadas a la clase base.' },
	{ statement = 'Un atributo de clase es compartido entre todas las instancias de esa clase.', answer = true, explanation = 'Los atributos definidos fuera de __init__ pertenecen a la clase, no a la instancia.' },
	{ statement = 'Una funcion lambda en Python puede contener multiples lineas de codigo.', answer = false, explanation = 'lambda solo acepta una expresion, no bloques multilinea.' },
	{ statement = 'Los parametros con valor por defecto deben ir despues de los parametros sin valor por defecto.', answer = true, explanation = 'def f(a, b=2) es correcto; def f(b=2, a) genera error de sintaxis.' },
	{ statement = 'El polimorfismo permite que metodos con el mismo nombre se comporten distinto en cada subclase.', answer = true, explanation = 'Cada subclase puede sobreescribir el metodo con su propia logica.' },
	{ statement = 'En Python, "class Perro:" crea una clase sin herencia explicita.', answer = true, explanation = 'Sin parentesis o con (object), la clase no hereda de otra clase definida.' },
	{ statement = 'Una variable definida dentro de una funcion es accesible fuera de ella.', answer = false, explanation = 'Las variables locales solo existen dentro del ambito de la funcion.' },
	{ statement = '"def f(*args)" permite pasar un numero variable de argumentos posicionales.', answer = true, explanation = '*args recolecta argumentos extra en una tupla dentro de la funcion.' },
	{ statement = 'Un metodo de clase recibe "self" como primer parametro, igual que un metodo de instancia.', answer = false, explanation = 'Un metodo de clase usa @classmethod y recibe "cls", no "self".' },
	{ statement = 'Se puede sobreescribir un metodo heredado definiendolo con el mismo nombre en la subclase.', answer = true, explanation = 'Esto se llama override. La subclase reemplaza el comportamiento del padre.' },
	{ statement = '"__str__" es un metodo especial que define como se imprime un objeto con print().', answer = true, explanation = '__str__ devuelve la representacion en string que usa print() y str().' },
	{ statement = 'Una propiedad (@property) en Python permite acceder a un metodo como si fuera un atributo.', answer = true, explanation = '@property convierte un metodo getter en un atributo de solo lectura.' },
	{ statement = 'En herencia, si la subclase no define __init__, usa el de la clase padre.', answer = true, explanation = 'Si no sobreescribes __init__, Python busca el constructor en la clase base.' },
}

return TrueFalseQuiz_W3
