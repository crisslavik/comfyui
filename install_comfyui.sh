#!/bin/bash
# ComfyUI Installation Script for AlmaLinux
# Supports custom model directory location

set -e  # Exit on any error

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}================================================${NC}"
echo -e "${GREEN}  ComfyUI Installation Script for AlmaLinux${NC}"
echo -e "${GREEN}================================================${NC}"
echo ""

# Check if running as root
if [ "$EUID" -eq 0 ]; then 
   echo -e "${RED}Please do not run this script as root/sudo${NC}"
   exit 1
fi

# Step 1: Check prerequisites
echo -e "${YELLOW}[1/11] Checking prerequisites...${NC}"
if ! command -v python3 &> /dev/null; then
    echo -e "${RED}Python3 not found. Installing...${NC}"
    sudo dnf install -y python3 python3-pip python3-devel
fi

PYTHON_VERSION=$(python3 --version | awk '{print $2}')
echo -e "${GREEN}Found Python ${PYTHON_VERSION}${NC}"

# Check for required packages
echo -e "${YELLOW}Installing system dependencies...${NC}"
sudo dnf install -y git gcc gcc-c++ make

# Check NVIDIA driver
if ! command -v nvidia-smi &> /dev/null; then
    echo -e "${RED}WARNING: nvidia-smi not found. Make sure NVIDIA drivers are installed!${NC}"
    read -p "Continue anyway? (y/n) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        exit 1
    fi
else
    echo -e "${GREEN}NVIDIA driver detected:${NC}"
    nvidia-smi --query-gpu=name --format=csv,noheader
fi

# Step 2: Ask for models directory
echo ""
echo -e "${YELLOW}[2/11] Setting up directories...${NC}"
echo -e "${GREEN}Where do you want to store ComfyUI models?${NC}"
echo -e "Examples: /mnt/cache, /mnt/storage, /home/$USER/models, /data"
read -p "Models directory path: " MODELS_BASE_DIR

# Expand ~ if used
MODELS_BASE_DIR="${MODELS_BASE_DIR/#\~/$HOME}"

# Create and verify the directory
if [ ! -d "$MODELS_BASE_DIR" ]; then
    echo -e "${YELLOW}Directory $MODELS_BASE_DIR does not exist.${NC}"
    read -p "Create it? (y/n) " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        sudo mkdir -p "$MODELS_BASE_DIR"
        sudo chown -R $USER:$USER "$MODELS_BASE_DIR"
        echo -e "${GREEN}Created $MODELS_BASE_DIR${NC}"
    else
        echo -e "${RED}Installation cancelled.${NC}"
        exit 1
    fi
fi

# Check if directory is writable
if [ ! -w "$MODELS_BASE_DIR" ]; then
    echo -e "${YELLOW}Making $MODELS_BASE_DIR writable...${NC}"
    sudo chown -R $USER:$USER "$MODELS_BASE_DIR"
fi

MODELS_DIR="$MODELS_BASE_DIR/ComfyUI/models"
OUTPUT_DIR="$MODELS_BASE_DIR/ComfyUI/output"

mkdir -p "$MODELS_DIR"
mkdir -p "$OUTPUT_DIR"

echo -e "${GREEN}Models will be stored in: $MODELS_DIR${NC}"
echo -e "${GREEN}Outputs will be stored in: $OUTPUT_DIR${NC}"

# Step 3: Set installation directory
INSTALL_DIR="$HOME/apps/ComfyUI"
echo -e "${YELLOW}ComfyUI will be installed to: $INSTALL_DIR${NC}"

# Step 4: Clone ComfyUI
echo ""
echo -e "${YELLOW}[3/11] Cloning ComfyUI repository...${NC}"
if [ -d "$INSTALL_DIR" ]; then
    echo -e "${RED}Directory $INSTALL_DIR already exists!${NC}"
    read -p "Remove and reinstall? (y/n) " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        rm -rf "$INSTALL_DIR"
    else
        echo -e "${RED}Installation cancelled.${NC}"
        exit 1
    fi
fi

mkdir -p ~/apps
cd ~/apps
git clone https://github.com/comfy-org/ComfyUI.git
cd ComfyUI

# Step 5: Create virtual environment
echo ""
echo -e "${YELLOW}[4/11] Creating Python virtual environment...${NC}"
python3 -m venv venv
source venv/bin/activate

# Step 6: Upgrade pip
echo ""
echo -e "${YELLOW}[5/11] Upgrading pip...${NC}"
pip install --upgrade pip

# Step 7: Install PyTorch with CUDA
echo ""
echo -e "${YELLOW}[6/11] Installing PyTorch with CUDA support...${NC}"
echo -e "${YELLOW}This may take several minutes (downloading ~2-3GB)...${NC}"
pip install torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu121

# Step 8: Install ComfyUI requirements
echo ""
echo -e "${YELLOW}[7/11] Installing ComfyUI requirements...${NC}"
pip install -r requirements.txt

# Step 9: Setup model and output directories with symlinks
echo ""
echo -e "${YELLOW}[8/11] Setting up model and output directories...${NC}"

# Backup and move any existing models
if [ -d "models" ] && [ "$(ls -A models)" ]; then
    echo -e "${YELLOW}Moving existing models to $MODELS_DIR...${NC}"
    cp -r models/* "$MODELS_DIR/"
fi

# Backup and move any existing outputs
if [ -d "output" ] && [ "$(ls -A output)" ]; then
    echo -e "${YELLOW}Moving existing outputs to $OUTPUT_DIR...${NC}"
    cp -r output/* "$OUTPUT_DIR/"
fi

# Remove old directories and create symlinks
rm -rf models output
ln -s "$MODELS_DIR" models
ln -s "$OUTPUT_DIR" output

echo -e "${GREEN}Created symlinks:${NC}"
ls -la | grep -E 'models|output'

# Step 10: Install ComfyUI Manager
echo ""
echo -e "${YELLOW}[9/11] Installing ComfyUI Manager...${NC}"
cd custom_nodes
git clone https://github.com/ltdrdata/ComfyUI-Manager.git
cd ComfyUI-Manager
pip install -r requirements.txt
cd ../..

# Step 11: Create startup script
echo ""
echo -e "${YELLOW}[10/11] Creating startup script...${NC}"
cat > start.sh << 'EOF'
#!/bin/bash
cd ~/apps/ComfyUI
source venv/bin/activate
python main.py --listen 0.0.0.0 --port 8188 "$@"
EOF

chmod +x start.sh

# Step 12: Setup alias and firewall
echo ""
echo -e "${YELLOW}[11/11] Final setup...${NC}"

# Add alias if not already present
if ! grep -q "alias comfyui=" ~/.bashrc; then
    echo "alias comfyui='$INSTALL_DIR/start.sh'" >> ~/.bashrc
    echo -e "${GREEN}Added 'comfyui' alias to ~/.bashrc${NC}"
fi

# Open firewall port
echo -e "${YELLOW}Opening firewall port 8188...${NC}"
if command -v firewall-cmd &> /dev/null; then
    sudo firewall-cmd --permanent --add-port=8188/tcp 2>/dev/null || echo -e "${YELLOW}Firewall not active or already configured${NC}"
    sudo firewall-cmd --reload 2>/dev/null || true
    echo -e "${GREEN}Firewall configured${NC}"
fi

# Deactivate venv for clean finish
deactivate

# Installation complete
echo ""
echo -e "${GREEN}================================================${NC}"
echo -e "${GREEN}  Installation Complete!${NC}"
echo -e "${GREEN}================================================${NC}"
echo ""
echo -e "${GREEN}Installation Directory:${NC} $INSTALL_DIR"
echo -e "${GREEN}Models Directory:${NC} $MODELS_DIR"
echo -e "${GREEN}Output Directory:${NC} $OUTPUT_DIR"
echo ""
echo -e "${YELLOW}To start ComfyUI:${NC}"
echo -e "  1. Run: ${GREEN}$INSTALL_DIR/start.sh${NC}"
echo -e "  2. Or reload your shell and run: ${GREEN}comfyui${NC}"
echo ""
echo -e "${YELLOW}Access ComfyUI at:${NC}"
echo -e "  Local:  ${GREEN}http://127.0.0.1:8188${NC}"
echo -e "  Network: ${GREEN}http://$(hostname):8188${NC}"
echo ""
echo -e "${YELLOW}To activate the alias without restarting shell:${NC}"
echo -e "  ${GREEN}source ~/.bashrc${NC}"
echo ""
echo -e "${GREEN}Happy generating!${NC}"