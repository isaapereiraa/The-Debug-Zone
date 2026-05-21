-- CoinsManager.luau · ModuleScript · ServerStorage
-- Sistema de monedas flotantes: recoger da +5s al timer y +50 puntos
-- Las monedas son COMPARTIDAS (primero en llegar se las lleva ? competencia)
-- ---------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")
local Players           = game:GetService("Players")

local function evt(name)
	if not ReplicatedStorage:FindFirstChild(name) then
		Instance.new("RemoteEvent", ReplicatedStorage).Name = name
	end
	return ReplicatedStorage[name]
end

local CoinCollectedEvent = evt("CoinCollected")  -- server ? client: avisar al jugador

-- Config
local COIN_TIME_BONUS   = 5     -- segundos extra al timer
local COIN_POINTS_BONUS = 50    -- puntos extra
local COIN_RESPAWN      = 45    -- segundos para que reaparezca
local COIN_SPAWN_INTERVAL = 20  -- segundos entre spawns de nuevas monedas
local COIN_MAX_IN_WORLD  = 12   -- máximo de monedas simultáneas en un mundo

local CoinsManager = {}

-- Guardamos referencias a las monedas activas por mundo
local activeCoins = {
	[2] = {},  -- Mundo 2
	[3] = {},  -- Mundo 3
}

-- Callbacks por mundo para aplicar bonus
local bonusCallbacks = {}

-- Límites del laboratorio para spawn aleatorio (World 2)
local LAB_BOUNDS = {
	minX = 108, maxX = 192,
	minZ = -16, maxZ = 56,
	y = 4,
}

-- Generar posición aleatoria dentro del laboratorio
local function randomLabPosition(): Vector3
	local x = LAB_BOUNDS.minX + math.random() * (LAB_BOUNDS.maxX - LAB_BOUNDS.minX)
	local z = LAB_BOUNDS.minZ + math.random() * (LAB_BOUNDS.maxZ - LAB_BOUNDS.minZ)
	return Vector3.new(x, LAB_BOUNDS.y, z)
end

-- -----------------------------------------------------------------------------
-- Registrar callback que aplica el bonus (llamado desde World2/3 Manager)
-- worldId: 2 o 3
-- callback: function(player, timeBonus, pointsBonus)
-- -----------------------------------------------------------------------------
function CoinsManager.RegisterBonusCallback(worldId, callback)
	bonusCallbacks[worldId] = callback
end

-- -----------------------------------------------------------------------------
-- Crear visual de moneda 3D animada
-- -----------------------------------------------------------------------------
local function createCoinVisual(position)
	local coin = Instance.new("Part")
	coin.Name = "Coin"
	coin.Shape = Enum.PartType.Cylinder
	coin.Size = Vector3.new(0.3, 2, 2)  -- cilindro plano tipo moneda
	coin.Material = Enum.Material.Neon
	coin.Color = Color3.fromRGB(255, 215, 0)
	coin.Anchored = true
	coin.CanCollide = false
	coin.Position = position
	coin.Orientation = Vector3.new(0, 0, 90)  -- plano vertical

	-- Glow
	local light = Instance.new("PointLight", coin)
	light.Color = Color3.fromRGB(255, 215, 0)
	light.Brightness = 2
	light.Range = 8

	-- Partículas sutiles
	local attach = Instance.new("Attachment", coin)
	local particle = Instance.new("ParticleEmitter", attach)
	particle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	particle.Color = ColorSequence.new(Color3.fromRGB(255, 215, 0))
	particle.Size = NumberSequence.new(0.3)
	particle.Lifetime = NumberRange.new(0.5, 1)
	particle.Rate = 10
	particle.Speed = NumberRange.new(0.5, 1.5)
	particle.SpreadAngle = Vector2.new(180, 180)

	-- Animación de rotación + flotar
	task.spawn(function()
		local startY = coin.Position.Y
		local t = 0
		while coin.Parent do
			t = t + 0.03
			coin.Orientation = Vector3.new(0, math.deg(t * 2), 90)
			coin.Position = Vector3.new(coin.Position.X, startY + math.sin(t) * 0.3, coin.Position.Z)
			task.wait(0.03)
		end
	end)

	return coin
end

-- -----------------------------------------------------------------------------
-- Hacer que una moneda sea recolectable
-- -----------------------------------------------------------------------------
local function makeCollectable(coin, worldId)
	local collected = false

	local touchConn
	touchConn = coin.Touched:Connect(function(hit)
		if collected then return end

		local char = hit.Parent
		local humanoid = char and char:FindFirstChildOfClass("Humanoid")
		local player = humanoid and Players:GetPlayerFromCharacter(char)
		if not player then return end

		collected = true
		touchConn:Disconnect()

		-- Aplicar bonus vía callback del mundo correspondiente
		if bonusCallbacks[worldId] then
			bonusCallbacks[worldId](player, COIN_TIME_BONUS, COIN_POINTS_BONUS)
		end

		-- Notificar cliente para efecto visual/sonido
		CoinCollectedEvent:FireClient(player, {
			timeBonus   = COIN_TIME_BONUS,
			pointsBonus = COIN_POINTS_BONUS,
		})

		-- Efecto visual de recolección
		local originalPos = coin.Position
		local tween = TweenService:Create(coin, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.1, 4, 4),
			Transparency = 1,
			Position = originalPos + Vector3.new(0, 4, 0),
		})
		tween:Play()

		task.wait(0.45)
		coin:Destroy()

		print(string.format("[Coins] %s recogió moneda en Mundo %d (+%ds, +%dpts)",
			player.Name, worldId, COIN_TIME_BONUS, COIN_POINTS_BONUS))

		-- Respawnear en posición aleatoria (World 2) o misma posición (otros) después del delay
		task.delay(COIN_RESPAWN, function()
			if not activeCoins[worldId] then return end
			local newPos = worldId == 2 and randomLabPosition() or originalPos
			local newCoin = createCoinVisual(newPos)
			newCoin.Parent = workspace
			makeCollectable(newCoin, worldId)
			table.insert(activeCoins[worldId], newCoin)
		end)
	end)
end

-- -----------------------------------------------------------------------------
-- Spawnar monedas en un mundo
-- positions: lista de Vector3 donde ubicar monedas
-- -----------------------------------------------------------------------------
function CoinsManager.SpawnCoinsInWorld(worldId, positions)
	-- Ensure the coin list exists (don't clear existing coins for late-joining players)
	if not activeCoins[worldId] then
		activeCoins[worldId] = {}
	end

	-- Stop periodic spawn if running (will restart below)
	CoinsManager.StopPeriodicSpawn(worldId)

	-- Only spawn initial coins if none exist yet
	local existingCount = 0
	for i = #activeCoins[worldId], 1, -1 do
		local coin = activeCoins[worldId][i]
		if coin and coin.Parent then
			existingCount = existingCount + 1
		else
			table.remove(activeCoins[worldId], i)
		end
	end

	if existingCount == 0 then
		local spawnPositions = positions
		if worldId == 2 then
			spawnPositions = {}
			local count = #positions
			for i = 1, count do
				table.insert(spawnPositions, randomLabPosition())
			end
		end

		for _, pos in ipairs(spawnPositions) do
			local coin = createCoinVisual(pos)
			coin.Parent = workspace
			makeCollectable(coin, worldId)
			table.insert(activeCoins[worldId], coin)
		end

		print(string.format("[Coins] %d monedas spawneadas en Mundo %d", #spawnPositions, worldId))
	else
		print(string.format("[Coins] %d monedas ya existen en Mundo %d — no se reemplazan", existingCount, worldId))
	end

	-- Restart periodic spawn regardless
	CoinsManager.StartPeriodicSpawn(worldId)
end

-- -----------------------------------------------------------------------------
-- Iniciar spawneo periódico de monedas (para que nuevos jugadores tengan monedas)
-- -----------------------------------------------------------------------------
local spawnThreads: {[number]: boolean} = {}

function CoinsManager.StartPeriodicSpawn(worldId)
	if spawnThreads[worldId] then return end
	spawnThreads[worldId] = true

	task.spawn(function()
		while spawnThreads[worldId] do
			task.wait(COIN_SPAWN_INTERVAL)
			if not spawnThreads[worldId] then break end
			if not activeCoins[worldId] then activeCoins[worldId] = {} end
			local count = #activeCoins[worldId]
			if count < COIN_MAX_IN_WORLD then
				local pos = worldId == 2 and randomLabPosition()
					or Vector3.new(450 + math.random(-25, 25), math.random() < 0.75 and 3 or 5.5, 20 + math.random(-15, 15))
				local coin = createCoinVisual(pos)
				coin.Parent = workspace
				makeCollectable(coin, worldId)
				table.insert(activeCoins[worldId], coin)
			end
		end
	end)
end

function CoinsManager.StopPeriodicSpawn(worldId)
	spawnThreads[worldId] = nil
end

-- -----------------------------------------------------------------------------
-- Limpiar todas las monedas de un mundo
-- -----------------------------------------------------------------------------
function CoinsManager.ClearCoinsInWorld(worldId)
	CoinsManager.StopPeriodicSpawn(worldId)
	if not activeCoins[worldId] then activeCoins[worldId] = {} end
	for _, coin in ipairs(activeCoins[worldId]) do
		if coin and coin.Parent then
			coin:Destroy()
		end
	end
	activeCoins[worldId] = {}
end

-- -----------------------------------------------------------------------------
-- Posiciones por defecto para cada mundo (ajústalas según tu mapa)
-- -----------------------------------------------------------------------------
CoinsManager.DEFAULT_POSITIONS = {
	[2] = {
		-- Mundo 2: Laboratorio Infectado (centro X˜150, Z˜20)
		Vector3.new(135, 5, 0),
		Vector3.new(165, 5, 0),
		Vector3.new(150, 5, 30),
		Vector3.new(130, 5, 10),
		Vector3.new(170, 5, 10),
		Vector3.new(150, 5, -10),
		Vector3.new(140, 5, 35),
	},
	[3] = {
		-- Mundo 3: Nucleo NEXUS (centro X˜450, Z˜20)
		-- La mayoría a Y=3 (altura del HumanoidRootPart, se recogen caminando)
		-- Unas pocas a Y=5.5 (requieren salto corto)
		Vector3.new(430, 3, 20),
		Vector3.new(470, 3, 20),
		Vector3.new(450, 3, 35),
		Vector3.new(440, 3, 5),
		Vector3.new(460, 5.5, 5),
		Vector3.new(450, 3, -10),
		Vector3.new(425, 5.5, 10),
	},
}

return CoinsManager