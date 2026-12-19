"""Local one-step diffusion with a weak image prior. No code downloaded from the model repo."""
import os
import math

os.environ.update(HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1", TOKENIZERS_PARALLELISM="false")
import numpy as np
from PIL import Image
import torch
from diffusers import UNet2DConditionModel, AutoencoderTiny, DEISMultistepScheduler
from transformers import CLIPTokenizer, CLIPTextModel
from fetch import MODEL

class Renderer:
    def __init__(self):
        if not torch.backends.mps.is_available():
            raise RuntimeError("Metal unavailable. Run on Apple silicon outside the sandbox.")
        self.dtype = torch.float16
        args = dict(torch_dtype=self.dtype, local_files_only=True, use_safetensors=True)
        self.tokenizer = CLIPTokenizer.from_pretrained(MODEL/'tokenizer', local_files_only=True)
        self.text = CLIPTextModel.from_pretrained(MODEL/'text_encoder', **args).eval().to("mps")
        self.net = UNet2DConditionModel.from_pretrained(MODEL/'unet', low_cpu_mem_usage=False, **args).eval().to("mps")
        self.vae = AutoencoderTiny.from_pretrained(MODEL/'vae', low_cpu_mem_usage=False, **args).eval().to("mps")
        self.scheduler = DEISMultistepScheduler.from_pretrained(MODEL/'scheduler', local_files_only=True)
        self.count = {k:sum(p.numel() for p in getattr(self,k).parameters()) for k in ['net','text','vae']}
        torch.mps.synchronize()

    @torch.inference_mode()
    def draw(self, base, prompt, seed, guide=0.14):
        if not 0 <= guide <= 1 or base.size not in ((256,256),(384,384),(512,512)):
            raise ValueError('Expected a 256, 384 or 512 square image and guide in [0,1]')
        ids=self.tokenizer(prompt, padding='max_length', max_length=77, truncation=True, return_tensors='pt').input_ids
        context=self.text(ids.to('mps'))[0]
        rgb=torch.from_numpy(np.array(base.convert('RGB'))).permute(2,0,1).unsqueeze(0)
        prior=self.vae.encode((rgb.float()/127.5-1).to('mps',dtype=self.dtype)).latents
        noise=torch.randn(prior.shape, generator=torch.Generator().manual_seed(seed)).to('mps',dtype=self.dtype)
        # This is an experimental conditioning mix, not a trained inpainting network.
        x=math.sqrt(1-guide**2)*noise+guide*prior
        self.scheduler.set_timesteps(1)
        t=self.scheduler.timesteps[0]
        pred=self.net(x,t.to('mps'),encoder_hidden_states=context).sample
        latent=self.scheduler.step(pred,t,x).prev_sample
        out=self.vae.decode(latent.to(self.dtype)).sample
        rgb=out[0].permute(1,2,0).float().cpu().numpy()
        if not np.isfinite(rgb).all(): raise ArithmeticError("Non-finite pixels")
        return Image.fromarray(np.rint(np.clip((rgb+1)*127.5,0,255)).astype('uint8'))
