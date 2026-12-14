# [PT-BR] Microarquitetura do Mini-SoC AES (v2.0) - trilha de Design RTL

O presente documento apresenta o detalhamento da microarquitetura do sistema do acelerador AES com interface SPI (v2.0).

## 1. Mudanças da v1.0 para a v2.0

### 1.1. Motivo

### 1.2. Resumo das mudanças

## 2. Microarquitetura do sistema (`minisoc_top`)

### 2.1. Operação do sistema

### 2.2. Diagrama expandido de blocos do sistema

### 2.3. RTL dos blocos do sistema e tomada de decisão

## 3. Microarquitetura do AES (`minisoc_aes`)

### 3.1. Princípios da microarquitetura da v2.0

### 3.2. Chaves de rodada

### 3.3. Interface do núcleo do *datapath* (`minisoc_aes_dp`)

#### 3.3.1. Rodada em 3 fases

#### 3.3.2. Seleção da chave de rodada (_token one-hot_)

#### 3.3.3. Controle e linha do tempo

### 3.4. Resumo das latências do AES

## 4. Máquina de estados (FSM) do RTL do topo (`minisoc_aes_top`)

### 4.1. Interface

### 4.2. Estados

### 4.3. Diagrama de estados

### 4.4. Caminho de dados do topo

## 5. Domínios de _clock_ e estratégia de CDC (_Clock Domain Crossing_)

### 5.1. Travessia de `spi_sclk` para `clk`

### 5.2. Travessia de `clk` para `sys_clk`

### 5.3. Travessia de `sys_clk` para `clk`

### 5.4. Sinal `MEM_SEL_AES`

## 6. Sequência de *reset* de `sys_clk`

### 6.1. Fases da sequência de reset

## 7. Frequências de operação e resultados de síntese

## 8. Decisões de projeto e pontos em aberto
