local HttpService        = game:GetService("HttpService")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage  = game:GetService("ReplicatedStorage")
local AIScriptGenerator  = require(game.ServerStorage.AIScriptGenerator)

local QueueManager = {}
QueueManager.Queue           = {}
QueueManager.CurrentSurvivor = nil
QueueManager.IsProcessing    = false
QueueManager._sessionActive  = false
QueueManager._spawnThread    = nil
QueueManager._entryDelay     = 1.5
QueueManager._waitingForPlayer = false


local CONFIG = {
	SpawnDelay         = 10,
	MaxQueueSize       = 5,
	QueueStartPosition = Vector3.new(0, 2.5, 75),
	QuarantinePosition = Vector3.new(0, 3.5, 44),
	RefugePosition     = Vector3.new(0, 3.5, -30),
	QueueSpacing       = 4,
}

-- Conceptos separados por nivel de dificultad
local CONCEPTS_BY_LEVEL = {
	[1] = {
		{ concept = "variables y tipos de datos",
			hint = "En Python las variables se asignan con = y los tipos básicos son int, float, str y bool. Por ejemplo: x = 5 (int) o nombre = 'Ana' (str)." },
		{ concept = "operadores aritméticos",
			hint = "Los operadores aritméticos en Python son: + suma, - resta, * multiplica, / divide (resultado float), // división entera, % módulo, ** potencia." },
		{ concept = "operadores lógicos and or not",
			hint = "Los operadores lógicos en Python son: and (ambos True), or (al menos uno True), not (invierte). Se usan en condiciones compuestas." },
		{ concept = "operadores de comparación",
			hint = "Los operadores de comparación en Python son: == igual, != diferente, < menor, > mayor, <= menor o igual, >= mayor o igual. Devuelven True o False." },
		{ concept = "asignación y expresiones booleanas",
			hint = "Una variable booleana guarda True o False. Las expresiones booleanas combinan comparaciones con operadores lógicos, como: es_mayor = edad >= 18 and tiene_id." },
	},
	[2] = {
		{ concept = "bucles for con range",
			hint = "range(n) genera números de 0 a n-1. range(a, b) va de a a b-1. range(a, b, step) avanza de step en step. Muy útil para iterar un número fijo de veces." },
		{ concept = "listas y métodos",
			hint = "Las listas en Python son mutables. Métodos clave: append(x) agrega al final, remove(x) elimina el primer x, len(lista) devuelve el tamaño, lista[i] accede por índice." },
		{ concept = "strings y métodos",
			hint = "Los strings tienen métodos útiles: upper(), lower(), strip(), split(sep), replace(old, new), len(s). Los strings son inmutables en Python." },
		{ concept = "funciones con parámetros y retorno",
			hint = "Una función puede recibir varios parámetros y devolver múltiples valores con return a, b. Los parámetros con valor por defecto se definen como def f(x=0)." },
		{ concept = "manejo de errores try-except",
			hint = "try ejecuta código que puede fallar. except ExceptionType captura el error específico. finally siempre se ejecuta. Usar except Exception as e para ver el mensaje." },
		{ concept = "diccionarios",
			hint = "Los diccionarios guardan pares clave-valor: d = {'clave': valor}. Acceso: d['clave']. Métodos: keys(), values(), items(), get(k, default)." },
	},
	[3] = {
		{ concept = "comprensión de listas",
			hint = "List comprehension: [expresión for item in iterable if condición]. Ejemplo: [x**2 for x in range(10) if x % 2 == 0]. Es más eficiente que un bucle for clásico." },
		{ concept = "funciones lambda",
			hint = "lambda parámetros: expresión crea funciones anónimas de una línea. Ejemplo: cuadrado = lambda x: x**2. Se usan con map(), filter() y sorted()." },
		{ concept = "clases y objetos",
			hint = "Una clase define un tipo personalizado con __init__(self, ...) como constructor. self referencia la instancia. Los métodos son funciones dentro de la clase." },
		{ concept = "recursión",
			hint = "Una función recursiva se llama a sí misma. Necesita un caso base (condición de parada) y un caso recursivo. Cuidado con el límite de recursión de Python (por defecto 1000)." },
		{ concept = "manejo de archivos",
			hint = "open(ruta, modo) abre archivos: 'r' leer, 'w' escribir, 'a' agregar. Usar with open(...) as f: asegura que se cierre automáticamente." },
		{ concept = "iteradores y generadores",
			hint = "Un generador usa yield en vez de return para producir valores uno a uno, sin cargar todo en memoria. next() obtiene el siguiente valor. Son memoria-eficientes." },
	},
}

-- Nivel actual de la sesión (se sobreescribe con StartSession)
local _currentLevel = 1
-- Reto actual en cuarentena (para GetCurrentHint / GetCurrentAnswer / IA Tutora)
local _currentConcept = nil
local _currentExpected = nil
local _currentChallenge = nil   -- ? NUEVO: guarda el challenge completo para la IA Tutora
local _lastStudentCode = ""     -- ? NUEVO: guarda el último código que envió el jugador


-- -------------------------------------------------------
--  CREAR NPC — Robot danado del apocalipsis
--  Aparecen como robots que llegan del exterior destruido
-- -------------------------------------------------------
function QueueManager.CreateSurvivor(queueIndex)
	local spawnPos = CONFIG.QueueStartPosition
		+ Vector3.new(0, 0, (queueIndex - 1) * CONFIG.QueueSpacing)

	local survivor = Instance.new("Model")
	survivor.Name  = "Robot_" .. HttpService:GenerateGUID(false):sub(1,8)

	local humanoid     = Instance.new("Humanoid", survivor)
	humanoid.WalkSpeed = 8
	humanoid.Health    = 100
	humanoid.MaxHealth = 100

	-- Colores metalicos de robot
	local metalColors = {
		BrickColor.new("Medium stone grey"),   -- gris clasico
		BrickColor.new("Dark stone grey"),     -- gris oscuro
		BrickColor.new("Smoky grey"),         -- gris humo
		BrickColor.new("Iron oxide"),          -- rojo oxidado
	}
	local metalColor = metalColors[math.random(1, #metalColors)]

	-- Torso (cuerpo metalico del robot)
	local torso = Instance.new("Part", survivor)
	torso.Name = "Torso"; torso.Size = Vector3.new(2,2,1)
	torso.BrickColor = metalColor
	torso.Material = Enum.Material.DiamondPlate
	torso.Position = spawnPos

	-- Placa en el pecho (detalle robotico)
	local chestPlate = Instance.new("Part", survivor)
	chestPlate.Name = "ChestPlate"; chestPlate.Size = Vector3.new(1.4, 1.2, 0.15)
	chestPlate.CanCollide = false
	chestPlate.BrickColor = BrickColor.new("Really black")
	chestPlate.Material = Enum.Material.SmoothPlastic
	chestPlate.Position = spawnPos + Vector3.new(0, 0.3, -0.5)
	local chestWeld = Instance.new("Weld", chestPlate)
	chestWeld.Part0, chestWeld.Part1 = torso, chestPlate
	chestWeld.C0 = CFrame.new(0, 0.3, -0.55)

	-- LED en el pecho (indicador de estado)
	local ledColor = Instance.new("Part", survivor)
	ledColor.Name = "ChestLED"; ledColor.Size = Vector3.new(0.3, 0.3, 0.15)
	ledColor.CanCollide = false
	ledColor.BrickColor = BrickColor.new("Cyan")
	ledColor.Material = Enum.Material.Neon
	ledColor.Position = spawnPos + Vector3.new(0, 0.3, -0.6)
	local ledWeld = Instance.new("Weld", ledColor)
	ledWeld.Part0, ledWeld.Part1 = torso, ledColor
	ledWeld.C0 = CFrame.new(0, 0.3, -0.6)
	local ledLight = Instance.new("PointLight", ledColor)
	ledLight.Color = Color3.fromRGB(0, 255, 255); ledLight.Brightness = 1; ledLight.Range = 4

	-- Head (cabeza robotica - caja angular)
	local head = Instance.new("Part", survivor)
	head.Name = "Head"; head.Size = Vector3.new(1.4, 1.3, 1.3)
	head.Shape = Enum.PartType.Block
	head.BrickColor = metalColor
	head.Material = Enum.Material.DiamondPlate
	head.TopSurface = Enum.SurfaceType.Smooth
	head.BottomSurface = Enum.SurfaceType.Smooth
	head.Position = spawnPos + Vector3.new(0, 2, 0)

	-- Visor/faceta del robot - barra oscura en los ojos
	local visor = Instance.new("Part", survivor)
	visor.Name = "Visor"; visor.Size = Vector3.new(1.5, 0.35, 0.2)
	visor.CanCollide = false
	visor.BrickColor = BrickColor.new("Really black")
	visor.Material = Enum.Material.SmoothPlastic
	visor.Position = head.Position + Vector3.new(0, 0.1, -0.65)
	local visorWeld = Instance.new("Weld", visor)
	visorWeld.Part0, visorWeld.Part1 = head, visor
	visorWeld.C0 = CFrame.new(0, 0.1, -0.65)

	-- Ojos roboticos (neon cyan/rojo alternando segun estado)
	local eyeColorChoices = {
		Color3.fromRGB(0, 255, 255),     -- cyan (funcional)
		Color3.fromRGB(255, 50, 50),     -- rojo (alerta)
		Color3.fromRGB(255, 200, 0),     -- amarillo (danado)
		Color3.fromRGB(0, 255, 100),     -- verde (operativo)
	}
	local eyeColor = eyeColorChoices[math.random(1, #eyeColorChoices)]

	local leftEye = Instance.new("Part", survivor)
	leftEye.Name = "LeftEye"; leftEye.Size = Vector3.new(0.25, 0.12, 0.15)
	leftEye.CanCollide = false
	leftEye.Color = eyeColor
	leftEye.Material = Enum.Material.Neon
	leftEye.Position = head.Position + Vector3.new(-0.25, 0.1, -0.7)
	local leftLight = Instance.new("PointLight", leftEye)
	leftLight.Color = eyeColor; leftLight.Brightness = 1.5; leftLight.Range = 6

	local rightEye = Instance.new("Part", survivor)
	rightEye.Name = "RightEye"; rightEye.Size = Vector3.new(0.25, 0.12, 0.15)
	rightEye.CanCollide = false
	rightEye.Color = eyeColor
	rightEye.Material = Enum.Material.Neon
	rightEye.Position = head.Position + Vector3.new(0.25, 0.1, -0.7)
	local rightLight = Instance.new("PointLight", rightEye)
	rightLight.Color = eyeColor; rightLight.Brightness = 1.5; rightLight.Range = 6

	-- Welds para ojos y visor
	local function weldPart(part, offset)
		local w = Instance.new("Weld", part)
		w.Part0, w.Part1, w.C0 = head, part, CFrame.new(offset)
	end
	weldPart(leftEye, Vector3.new(-0.25, 0.1, -0.7))
	weldPart(rightEye, Vector3.new(0.25, 0.1, -0.7))

	-- Antena en la cabeza
	local antenna = Instance.new("Part", survivor)
	antenna.Name = "Antenna"; antenna.Size = Vector3.new(0.1, 0.8, 0.1)
	antenna.CanCollide = false
	antenna.BrickColor = BrickColor.new("Medium stone grey")
	antenna.Material = Enum.Material.Metal
	antenna.Position = head.Position + Vector3.new(0, 1.05, 0)
	weldPart(antenna, Vector3.new(0, 0.95, 0))

	-- Punta de antena (LED)
	local antennaTip = Instance.new("Part", survivor)
	antennaTip.Name = "AntennaTip"; antennaTip.Size = Vector3.new(0.2, 0.2, 0.2)
	antennaTip.Shape = Enum.PartType.Ball; antennaTip.CanCollide = false
	antennaTip.Color = eyeColor
	antennaTip.Material = Enum.Material.Neon
	antennaTip.Position = head.Position + Vector3.new(0, 1.5, 0)
	local tipWeld = Instance.new("Weld", antennaTip)
	tipWeld.Part0, tipWeld.Part1, tipWeld.C0 = head, antennaTip, CFrame.new(0, 1.4, 0)

	-- Arms & Legs (metalicos, tipo robot)
	local function limb(name, sz, isArm, offset)
		local p = Instance.new("Part", survivor)
		p.Name = name; p.Size = sz
		p.BrickColor = metalColor
		p.Material = Enum.Material.DiamondPlate
		p.Position = spawnPos + offset
		return p
	end

	local leftArm  = limb("Left Arm",  Vector3.new(1,2,1), true, Vector3.new(-1.5,0,0))
	local rightArm = limb("Right Arm", Vector3.new(1,2,1), true, Vector3.new(1.5,0,0))
	local leftLeg  = limb("Left Leg",  Vector3.new(1,2,1), false, Vector3.new(-0.5,-2,0))
	local rightLeg = limb("Right Leg", Vector3.new(1,2,1), false, Vector3.new(0.5,-2,0))

	-- Welds del cuerpo
	local function weld(p0, p1, c0)
		local w = Instance.new("Weld", p0)
		w.Part0, w.Part1, w.C0 = p0, p1, c0
	end
	weld(torso, head,     CFrame.new(0,2,0))
	weld(torso, leftArm,  CFrame.new(-1.5,0,0))
	weld(torso, rightArm, CFrame.new(1.5,0,0))
	weld(torso, leftLeg,  CFrame.new(-0.5,-2,0))
	weld(torso, rightLeg, CFrame.new(0.5,-2,0))

	-- HumanoidRootPart (invisible)
	local root = Instance.new("Part", survivor)
	root.Name = "HumanoidRootPart"; root.Size = Vector3.new(2,2,1)
	root.Transparency = 1; root.CanCollide = false
	root.Position = spawnPos
	local rw = Instance.new("Weld", root)
	rw.Part0, rw.Part1, rw.C0 = root, torso, CFrame.new()

	survivor.PrimaryPart = root

	-- Particulas de danos (chispas electricas en vez de humo verde)
	local sparks = Instance.new("ParticleEmitter", head)
	sparks.Texture = "rbxasset://textures/particles/spark.dds"
	sparks.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 200, 50)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 100, 0)),
	})
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	sparks.Lifetime = NumberRange.new(0.3, 0.8)
	sparks.Rate = 2
	sparks.Speed = NumberRange.new(1, 3)
	sparks.SpreadAngle = Vector2.new(30, 30)
	sparks.Enabled = true

	-- Tags
	local t = Instance.new("BoolValue", survivor); t.Name = "IsSurvivor"
	local c = Instance.new("StringValue", survivor); c.Name = "ChallengeData"

	return survivor
end

-- -------------------------------------------------------
--  MOVER NPC (pathfinding con fallback directo)
-- -------------------------------------------------------
function QueueManager.MoveSurvivorTo(survivor, target)
	if not survivor or not survivor.Parent then return end
	local humanoid = survivor:FindFirstChild("Humanoid")
	local root     = survivor:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root then return end

	-- Intentar pathfinding
	local path = PathfindingService:CreatePath({
		AgentRadius = 2, AgentHeight = 5, AgentCanJump = false, WaypointSpacing = 3
	})
	local ok = pcall(function() path:ComputeAsync(root.Position, target) end)

	if ok and path.Status == Enum.PathStatus.Success then
		for _, wp in ipairs(path:GetWaypoints()) do
			if not QueueManager._sessionActive then return end
			if not survivor.Parent then return end
			humanoid:MoveTo(wp.Position)
			-- Timeout de 6 s por waypoint para no colgarse
			local arrived = false
			local conn = humanoid.MoveToFinished:Connect(function() arrived = true end)
			local t0 = tick()
			while not arrived and (tick() - t0) < 6 do task.wait(0.1) end
			conn:Disconnect()
		end
	else
		-- Fallback: movimiento directo
		humanoid:MoveTo(target)
		local arrived = false
		local conn = humanoid.MoveToFinished:Connect(function() arrived = true end)
		local t0 = tick()
		while not arrived and (tick() - t0) < 15 do task.wait(0.1) end
		conn:Disconnect()
	end
end

-- -------------------------------------------------------
--  GENERAR RETO
-- -------------------------------------------------------
function QueueManager.GenerateChallenge(survivor)
	local pool  = CONCEPTS_BY_LEVEL[_currentLevel] or CONCEPTS_BY_LEVEL[1]
	local entry = pool[math.random(1, #pool)]
	local concept = entry.concept

	print("[QueueManager] Generando reto (nivel " .. _currentLevel .. "): " .. concept)
	local challenge = AIScriptGenerator.GenerateScript(concept)

	if challenge and challenge.code then
		-- Quitar TODAS las lineas de comentario (#...) que ChatGPT agrega
		local function stripComments(str)
			return str:gsub("(^|\n)[%s]*#[^\n]*", "")
		end
		local cleanCode = stripComments(challenge.code):gsub("^\n+", "")
		local cleanExpected = stripComments(challenge.expected or ""):gsub("^\n+", "")
		challenge.code     = cleanCode
		challenge.expected = cleanExpected
		challenge.hint     = entry.hint
		challenge.concept  = concept
		survivor.ChallengeData.Value = HttpService:JSONEncode(challenge)
		_currentConcept   = entry.hint
		_currentExpected  = cleanExpected
		_currentChallenge = challenge   -- ? NUEVO: guardamos el challenge completo
		print("[QueueManager] Reto listo")
		return true
	end

	warn("[QueueManager] API falló — usando reto por defecto")
	local DEFAULT_POOL = {
		{
			code      = "x = 5\ny = '10'\nresult = x + y",
			expected  = "x = 5\ny = 10\nresult = x + y",
			isCorrect = false,
		},
		{
			code      = "edad = int('18')\nif edad => 18:\n    print('Mayor')",
			expected  = "edad = int('18')\nif edad >= 18:\n    print('Mayor')",
			isCorrect = false,
		},
		{
			code      = "nums = [1, 2, 3]\nfor i = range(len(nums)):\n    print(i)",
			expected  = "nums = [1, 2, 3]\nfor i in range(len(nums)):\n    print(i)",
			isCorrect = false,
		},
		{
			code      = "a = True\nb = False\nif a or b = True:\n    print('ok')",
			expected  = "a = True\nb = False\nif a or b == True:\n    print('ok')",
			isCorrect = false,
		},
		{
			code      = "def suma(x y):\n    return x + y",
			expected  = "def suma(x, y):\n    return x + y",
			isCorrect = false,
		},
		{
			code      = "nombre = 'Ana'\nif nombre == 'Ana':\nprint('Hola')",
			expected  = "nombre = 'Ana'\nif nombre == 'Ana':\n    print('Hola')",
			isCorrect = false,
		},
	}
	local fallback = DEFAULT_POOL[math.random(#DEFAULT_POOL)]
	survivor.ChallengeData.Value = HttpService:JSONEncode(fallback)
	_currentConcept   = entry.hint
	_currentExpected  = fallback.expected
	_currentChallenge = fallback   -- ? NUEVO
	return false
end

-- -------------------------------------------------------
--  PROCESAR SIGUIENTE NPC
-- -------------------------------------------------------
function QueueManager.ProcessNext()
	if QueueManager.IsProcessing then return end
	if not QueueManager._sessionActive then return end
	if #QueueManager.Queue == 0 then return end

	QueueManager.IsProcessing = true

	local survivor = table.remove(QueueManager.Queue, 1)
	QueueManager.CurrentSurvivor = survivor

	print("[QueueManager] NPC saliendo de la cola ? cuarentena: " .. survivor.Name)

	-- Generar reto en paralelo
	local challengeReady = false
	task.spawn(function()
		QueueManager.GenerateChallenge(survivor)
		challengeReady = true
	end)

	-- Mover a cuarentena — el jugador VE al NPC caminar
	QueueManager.MoveSurvivorTo(survivor, CONFIG.QuarantinePosition)

	-- El NPC llegó. Actualizar cola (los demás avanzan)
	QueueManager.UpdateQueuePositions()

	if not QueueManager._sessionActive then
		QueueManager.IsProcessing = false; return
	end

	-- Pausa corta para que el jugador vea al NPC llegar y pararse
	task.wait(0.3)

	-- Esperar reto si la API todavía no respondió (máx 8 s)
	local waited = 0
	while not challengeReady and waited < 8 do
		task.wait(0.2); waited = waited + 0.2
	end

	if not QueueManager._sessionActive then
		QueueManager.IsProcessing = false; return
	end

	-- Mostrar editor al cliente
	local ev = ReplicatedStorage:FindFirstChild("ShowChallengeEvent")
	if ev and survivor.ChallengeData.Value ~= "" then
		ev:FireAllClients(survivor.ChallengeData.Value)
		print("[QueueManager] Editor mostrado")
	end

	QueueManager.IsProcessing = false
end

-- -------------------------------------------------------
--  ACTUALIZAR POSICIONES DE COLA (avanzar)
-- -------------------------------------------------------
function QueueManager.UpdateQueuePositions()
	for i, s in ipairs(QueueManager.Queue) do
		local pos = CONFIG.QueueStartPosition + Vector3.new(0,0,(i-1)*CONFIG.QueueSpacing)
		task.spawn(function() QueueManager.MoveSurvivorTo(s, pos) end)
	end
end

-- -------------------------------------------------------
--  ADMITIR AL REFUGIO (correcto o incorrecto)
-- -------------------------------------------------------
function QueueManager.AdmitToRefuge()
	local survivor = QueueManager.CurrentSurvivor
	if not survivor then return end
	print("[QueueManager] NPC al refugio: " .. survivor.Name)

	QueueManager.CurrentSurvivor = nil
	QueueManager._waitingForPlayer = true

	-- Mover al refugio en background (no bloquear)
	task.spawn(function()
		QueueManager.MoveSurvivorTo(survivor, CONFIG.RefugePosition)
		task.wait(0.5)
		if survivor and survivor.Parent then survivor:Destroy() end
	end)

	-- NO llamamos ProcessNext aquí automáticamente.
	-- El cliente debe pulsar "Siguiente" ? fire NextChallengeRequest ?
	-- MainGame invoca QueueManager.RequestNext()
end

-- -------------------------------------------------------
--  SOLICITAR SIGUIENTE NPC (llamado desde MainGame cuando
--  el cliente pulsa "Siguiente")
-- -------------------------------------------------------
function QueueManager.RequestNext()
	QueueManager._waitingForPlayer = false
	if not QueueManager._sessionActive then return false end
	if QueueManager.IsProcessing then return false end
	if #QueueManager.Queue == 0 then return false end

	task.spawn(function()
		QueueManager.ProcessNext()
	end)
	return true
end

-- -------------------------------------------------------
--  INICIAR SESIÓN
-- -------------------------------------------------------
function QueueManager.StartSession(maxNPCs, entryDelay, level)
	-- Reset completo de estado
	QueueManager._sessionActive  = true
	QueueManager._entryDelay     = entryDelay or 1.5
	-- Mundo 1 (Refugio) siempre usa conceptos de variables y operadores (nivel 1),
	-- sin importar la dificultad elegida.
	_currentLevel                = 1
	_currentConcept              = nil
	_currentExpected             = nil
	_currentChallenge            = nil   -- ? NUEVO: reset
	_lastStudentCode             = ""    -- ? NUEVO: reset
	QueueManager.Queue           = {}
	QueueManager.CurrentSurvivor = nil
	QueueManager.IsProcessing    = false
	QueueManager._waitingForPlayer = false

	-- Limpiar NPCs anteriores que pudieran haber quedado
	local folder = workspace:FindFirstChild("Survivors")
	if folder then
		for _, child in ipairs(folder:GetChildren()) do
			child:Destroy()
		end
	end

	local totalSpawned = 0
	print(string.format("[QueueManager] Sesión arrancando | maxNPCs=%d | entryDelay=%.1fs", maxNPCs, entryDelay))

	QueueManager._spawnThread = task.spawn(function()

		-- Spawn inmediato del primer NPC para que se vea de una
		do
			local s = QueueManager.CreateSurvivor(1)
			s.Parent = workspace.Survivors
			table.insert(QueueManager.Queue, s)
			totalSpawned = 1
			print("[QueueManager] NPC 1/" .. maxNPCs .. " en posición inicial")
		end

		-- Generar reto del primer NPC inmediatamente (en paralelo con el movimiento)
		local firstSurvivor = QueueManager.Queue[1]
		local firstChallengeReady = false
		if firstSurvivor then
			task.spawn(function()
				QueueManager.GenerateChallenge(firstSurvivor)
				firstChallengeReady = true
			end)
		end

		-- Arrancar el primero sin espera adicional
		task.spawn(function() QueueManager.ProcessNext() end)

		-- Seguir spawneando el resto cada SpawnDelay
		while QueueManager._sessionActive and totalSpawned < maxNPCs do
			task.wait(CONFIG.SpawnDelay)
			if not QueueManager._sessionActive then break end

			if #QueueManager.Queue < CONFIG.MaxQueueSize then
				totalSpawned = totalSpawned + 1
				local idx = #QueueManager.Queue + 1
				local s = QueueManager.CreateSurvivor(idx)
				s.Parent = workspace.Survivors
				table.insert(QueueManager.Queue, s)
				print(string.format("[QueueManager] NPC %d/%d en cola", totalSpawned, maxNPCs))

				if not QueueManager.IsProcessing and QueueManager.CurrentSurvivor == nil and not QueueManager._waitingForPlayer then
					print("[QueueManager] Chain roto detectado — arrancando ProcessNext")
					task.spawn(function() QueueManager.ProcessNext() end)
				end
			end
		end

		print("[QueueManager] Spawn loop terminado")
	end)
end

-- -------------------------------------------------------
--  DETENER SESIÓN
-- -------------------------------------------------------
function QueueManager.StopSession()
	QueueManager._sessionActive = false

	if QueueManager._spawnThread then
		task.cancel(QueueManager._spawnThread)
		QueueManager._spawnThread = nil
	end

	local folder = workspace:FindFirstChild("Survivors")
	if folder then
		for _, child in ipairs(folder:GetChildren()) do child:Destroy() end
	end

	QueueManager.Queue           = {}
	QueueManager.CurrentSurvivor = nil
	QueueManager.IsProcessing    = false
	QueueManager._waitingForPlayer = false
	_currentChallenge            = nil   -- ? NUEVO
	_lastStudentCode             = ""    -- ? NUEVO

	print("[QueueManager] Sesión detenida — NPCs limpiados")
end

-- -------------------------------------------------------
--  HERRAMIENTAS: acceso al reto actual
-- -------------------------------------------------------

-- Termómetro (nivel 2): devuelve la pista teórica del reto en cuarentena
function QueueManager.GetCurrentHint()
	return _currentConcept
end

-- Pistola UV (nivel 3): devuelve el código correcto del reto en cuarentena
function QueueManager.GetCurrentAnswer()
	return _currentExpected
end

-- -------------------------------------------------------
--  NUEVAS FUNCIONES PARA IA TUTORA
-- -------------------------------------------------------

-- Guarda el código que el jugador escribió en el editor (llamado antes de validar)
function QueueManager.SetLastStudentCode(code)
	_lastStudentCode = code or ""
end

-- Devuelve el último código enviado por el jugador
function QueueManager.GetLastStudentCode()
	return _lastStudentCode
end

-- Devuelve el challenge completo actual (code, expected, concept, hint)
function QueueManager.GetCurrentChallenge()
	return _currentChallenge
end

-- -------------------------------------------------------
--  INICIALIZAR
-- -------------------------------------------------------
function QueueManager.Initialize(config)
	if config then
		for k, v in pairs(config) do CONFIG[k] = v end
	end

	if not workspace:FindFirstChild("Survivors") then
		local f = Instance.new("Folder", workspace); f.Name = "Survivors"
	end

	print("[QueueManager] Listo — CONFIG:")
	print("  QueueStart:  ", CONFIG.QueueStartPosition)
	print("  Quarantine:  ", CONFIG.QuarantinePosition)
	print("  Refuge:      ", CONFIG.RefugePosition)
end


return QueueManager