import * as THREE from 'three';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';

function createRng(seed = 20261209) {
    let state = seed >>> 0;
    return () => {
        state = (1664525 * state + 1013904223) >>> 0;
        return state / 4294967296;
    };
}

function createBrushedMetalMap(size = 256) {
    const canvas = document.createElement('canvas');
    canvas.width = size;
    canvas.height = size;
    const ctx = canvas.getContext('2d');
    const rand = createRng(91042);

    ctx.fillStyle = '#909090';
    ctx.fillRect(0, 0, size, size);

    for (let y = 0; y < size; y++) {
        const shade = Math.round(124 + rand() * 34);
        ctx.fillStyle = `rgb(${shade},${shade},${shade})`;
        ctx.fillRect(0, y, size, 1);
    }

    for (let i = 0; i < 650; i++) {
        const x = rand() * size;
        const y = rand() * size;
        const w = 10 + rand() * 38;
        const alpha = 0.04 + rand() * 0.08;
        ctx.fillStyle = rand() > 0.5 ? `rgba(255,255,255,${alpha})` : `rgba(18,24,42,${alpha})`;
        ctx.fillRect(x, y, w, 1);
    }

    const texture = new THREE.CanvasTexture(canvas);
    texture.wrapS = THREE.RepeatWrapping;
    texture.wrapT = THREE.RepeatWrapping;
    texture.repeat.set(3, 3);
    texture.colorSpace = THREE.NoColorSpace;
    return texture;
}

function buildPlateAssembly(roughnessMap) {
    const plateGroup = new THREE.Group();
    const disposables = { geometries: [], materials: [] };
    const track = (geo, mat) => {
        if (geo) disposables.geometries.push(geo);
        if (mat) disposables.materials.push(mat);
    };

    // Real competition bumper plate profile (0.45m nominal outer diameter scaled for hero stage)
    // Oriented as a cross-section revolved around Y, then tilted to face camera
    const bumperProfile = [
        new THREE.Vector2(0.24, -0.07),
        new THREE.Vector2(0.32, -0.07),
        new THREE.Vector2(0.35, -0.045),
        new THREE.Vector2(0.86, -0.045),
        new THREE.Vector2(0.92, -0.095),
        new THREE.Vector2(1.06, -0.095),
        new THREE.Vector2(1.09, -0.07),
        new THREE.Vector2(1.09, 0.07),
        new THREE.Vector2(1.06, 0.095),
        new THREE.Vector2(0.92, 0.095),
        new THREE.Vector2(0.86, 0.045),
        new THREE.Vector2(0.35, 0.045),
        new THREE.Vector2(0.32, 0.07),
        new THREE.Vector2(0.24, 0.07),
    ];

    const plateGeo = new THREE.LatheGeometry(bumperProfile, 72);
    plateGeo.rotateX(Math.PI / 2);

    const anodizedMat = new THREE.MeshStandardMaterial({
        color: 0x262d3d,
        metalness: 0.88,
        roughness: 0.24,
        roughnessMap,
        bumpMap: roughnessMap,
        bumpScale: 0.008,
    });
    track(plateGeo, anodizedMat);

    const mainPlate = new THREE.Mesh(plateGeo, anodizedMat);
    plateGroup.add(mainPlate);

    // Machined center sleeve hub
    const hubProfile = [
        new THREE.Vector2(0.14, -0.105),
        new THREE.Vector2(0.245, -0.105),
        new THREE.Vector2(0.26, -0.088),
        new THREE.Vector2(0.26, 0.088),
        new THREE.Vector2(0.245, 0.105),
        new THREE.Vector2(0.14, 0.105),
    ];
    const hubGeo = new THREE.LatheGeometry(hubProfile, 48);
    hubGeo.rotateX(Math.PI / 2);

    const steelMat = new THREE.MeshStandardMaterial({
        color: 0xdbe4ff,
        metalness: 0.95,
        roughness: 0.14,
    });
    track(hubGeo, steelMat);
    plateGroup.add(new THREE.Mesh(hubGeo, steelMat));

    // Chamfered Gym Atlas cobalt & electric-volt accent rings
    const indigoRingGeo = new THREE.TorusGeometry(0.88, 0.017, 16, 84);
    const indigoRingMat = new THREE.MeshStandardMaterial({
        color: 0x3b4bff,
        emissive: 0x3b4bff,
        emissiveIntensity: 0.95,
        metalness: 0.4,
        roughness: 0.22,
    });
    track(indigoRingGeo, indigoRingMat);

    const frontIndigoRing = new THREE.Mesh(indigoRingGeo, indigoRingMat);
    frontIndigoRing.position.z = 0.058;
    plateGroup.add(frontIndigoRing);

    const backIndigoRing = new THREE.Mesh(indigoRingGeo, indigoRingMat);
    backIndigoRing.position.z = -0.058;
    plateGroup.add(backIndigoRing);

    const cyanRingGeo = new THREE.TorusGeometry(0.36, 0.012, 14, 64);
    const cyanRingMat = new THREE.MeshStandardMaterial({
        color: 0xc8f53b,
        emissive: 0xc8f53b,
        emissiveIntensity: 1.05,
        metalness: 0.3,
        roughness: 0.2,
    });
    track(cyanRingGeo, cyanRingMat);

    const frontCyanRing = new THREE.Mesh(cyanRingGeo, cyanRingMat);
    frontCyanRing.position.z = 0.068;
    plateGroup.add(frontCyanRing);

    // 3 radial structural spokes (1 InstancedMesh draw call)
    const spokeGeo = new THREE.BoxGeometry(0.088, 0.46, 0.115);
    const spokeMat = new THREE.MeshStandardMaterial({
        color: 0x1c2333,
        metalness: 0.9,
        roughness: 0.22,
        roughnessMap,
    });
    track(spokeGeo, spokeMat);

    const spokeMesh = new THREE.InstancedMesh(spokeGeo, spokeMat, 3);
    const dummy = new THREE.Object3D();
    for (let i = 0; i < 3; i++) {
        const angle = (i * Math.PI * 2) / 3;
        dummy.position.set(Math.sin(angle) * 0.61, Math.cos(angle) * 0.61, 0);
        dummy.rotation.set(0, 0, -angle);
        dummy.updateMatrix();
        spokeMesh.setMatrixAt(i, dummy.matrix);
    }
    spokeMesh.instanceMatrix.needsUpdate = true;
    plateGroup.add(spokeMesh);

    // 12 beveled outer grip lugs for realistic machined competition hardware
    const lugGeo = new THREE.BoxGeometry(0.055, 0.11, 0.205);
    const lugMat = new THREE.MeshStandardMaterial({
        color: 0x354058,
        metalness: 0.9,
        roughness: 0.2,
        roughnessMap,
    });
    track(lugGeo, lugMat);

    const lugMesh = new THREE.InstancedMesh(lugGeo, lugMat, 12);
    for (let i = 0; i < 12; i++) {
        const angle = (i * Math.PI * 2) / 12;
        dummy.position.set(Math.sin(angle) * 1.045, Math.cos(angle) * 1.045, 0);
        dummy.rotation.set(0, 0, -angle);
        dummy.updateMatrix();
        lugMesh.setMatrixAt(i, dummy.matrix);
    }
    lugMesh.instanceMatrix.needsUpdate = true;
    plateGroup.add(lugMesh);

    return { plateGroup, disposables };
}

function buildOrbitalSystem() {
    const orbitGroup = new THREE.Group();
    const disposables = { geometries: [], materials: [] };

    const ringSpecs = [
        { radius: 1.48, tube: 0.009, tiltX: 0.68, tiltY: 0.25, color: 0x3b4bff, opacity: 0.55 },
        { radius: 1.84, tube: 0.008, tiltX: -0.52, tiltY: 0.62, color: 0xc8f53b, opacity: 0.45 },
        { radius: 2.24, tube: 0.007, tiltX: 0.28, tiltY: -0.48, color: 0x9cb9ff, opacity: 0.28 },
    ];

    const rings = [];
    for (const spec of ringSpecs) {
        const geo = new THREE.TorusGeometry(spec.radius, spec.tube, 12, 112);
        const mat = new THREE.MeshBasicMaterial({
            color: spec.color,
            transparent: true,
            opacity: spec.opacity,
        });
        disposables.geometries.push(geo);
        disposables.materials.push(mat);

        const mesh = new THREE.Mesh(geo, mat);
        mesh.rotation.set(spec.tiltX, spec.tiltY, 0);
        orbitGroup.add(mesh);
        rings.push({ mesh, spec });
    }

    // 18 ecosystem micro-nodes (single InstancedMesh draw call)
    const nodeCount = 18;
    const nodeGeo = new THREE.IcosahedronGeometry(0.032, 1);
    const nodeMat = new THREE.MeshBasicMaterial({ color: 0xffffff });
    disposables.geometries.push(nodeGeo);
    disposables.materials.push(nodeMat);

    const nodeMesh = new THREE.InstancedMesh(nodeGeo, nodeMat, nodeCount);
    const color = new THREE.Color();
    const nodeMeta = [];
    for (let i = 0; i < nodeCount; i++) {
        const ringIndex = i % ringSpecs.length;
        const phase = (i / nodeCount) * Math.PI * 2;
        const speed = 0.22 + ringIndex * 0.08;
        nodeMeta.push({ ringIndex, phase, speed });

        color.setHex(i % 2 === 0 ? 0xc8f53b : 0x819dff);
        nodeMesh.setColorAt(i, color);
    }
    if (nodeMesh.instanceColor) nodeMesh.instanceColor.needsUpdate = true;
    orbitGroup.add(nodeMesh);

    const dummy = new THREE.Object3D();
    const localVec = new THREE.Vector3();

    function updateNodes(elapsed) {
        for (let i = 0; i < nodeCount; i++) {
            const { ringIndex, phase, speed } = nodeMeta[i];
            const ring = rings[ringIndex];
            const angle = phase + elapsed * speed;
            localVec.set(
                Math.cos(angle) * ring.spec.radius,
                Math.sin(angle) * ring.spec.radius,
                0,
            );
            localVec.applyEuler(ring.mesh.rotation);
            dummy.position.copy(localVec);
            const pulse = 0.88 + 0.22 * Math.sin(elapsed * 2 + i);
            dummy.scale.setScalar(pulse);
            dummy.updateMatrix();
            nodeMesh.setMatrixAt(i, dummy.matrix);
        }
        nodeMesh.instanceMatrix.needsUpdate = true;
    }

    return { orbitGroup, rings, updateNodes, disposables };
}

function buildPrecisionTicks() {
    const count = 72;
    const rand = createRng(7741);
    const tickGeo = new THREE.BoxGeometry(0.016, 0.075, 0.016);
    const tickMat = new THREE.MeshBasicMaterial({
        color: 0xffffff,
        transparent: true,
        opacity: 0.34,
    });
    const ticks = new THREE.InstancedMesh(tickGeo, tickMat, count);
    const dummy = new THREE.Object3D();
    const color = new THREE.Color();

    for (let i = 0; i < count; i++) {
        const spreadX = (rand() - 0.38) * 10.5;
        const spreadY = (rand() - 0.5) * 5.8;
        const depthZ = -1.2 - rand() * 3.8;
        dummy.position.set(spreadX, spreadY, depthZ);
        dummy.rotation.set(rand() * 0.4, rand() * 0.6, rand() * Math.PI);
        const s = 0.65 + rand() * 1.1;
        dummy.scale.set(s, s * (0.8 + rand() * 0.9), s);
        dummy.updateMatrix();
        ticks.setMatrixAt(i, dummy.matrix);
        color.setHex(rand() > 0.35 ? 0x465fff : 0xc8f53b);
        ticks.setColorAt(i, color);
    }
    ticks.instanceMatrix.needsUpdate = true;
    if (ticks.instanceColor) ticks.instanceColor.needsUpdate = true;

    return {
        ticks,
        disposables: { geometries: [tickGeo], materials: [tickMat] },
    };
}

function mountHeroScene() {
    const canvas = document.querySelector('[data-atlas-hero-3d]');
    const heroSection = canvas?.closest('.studio-hero-stage, .home-hero');
    if (!canvas || !heroSection) return;
    const isCenteredStage = heroSection.classList.contains('studio-hero-stage');

    let renderer;
    try {
        renderer = new THREE.WebGLRenderer({
            canvas,
            antialias: true,
            alpha: true,
            powerPreference: 'high-performance',
        });
    } catch {
        return;
    }

    renderer.outputColorSpace = THREE.SRGBColorSpace;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.15;
    renderer.setClearColor(0x000000, 0);

    const scene = new THREE.Scene();
    const camera = new THREE.PerspectiveCamera(38, 1, 0.1, 40);
    camera.position.set(0, 0.05, isCenteredStage ? 5.4 : 6.2);

    const pmremGenerator = new THREE.PMREMGenerator(renderer);
    const roomEnv = new RoomEnvironment();
    const envTarget = pmremGenerator.fromScene(roomEnv, 0.04);
    scene.environment = envTarget.texture;
    scene.environmentIntensity = 1.15;
    roomEnv.dispose();
    pmremGenerator.dispose();

    const hemiLight = new THREE.HemisphereLight(0xc2d0ff, 0x090b10, 1.1);
    scene.add(hemiLight);

    const keyLight = new THREE.DirectionalLight(0xfff8eb, 2.75);
    keyLight.position.set(4.5, 4.6, 5.2);
    scene.add(keyLight);

    const rimLight = new THREE.DirectionalLight(0x465fff, 2.6);
    rimLight.position.set(-4.4, -1.6, 2.8);
    scene.add(rimLight);

    const bounceLight = new THREE.DirectionalLight(0xc8f53b, 1.25);
    bounceLight.position.set(1.2, -3.8, 2.6);
    scene.add(bounceLight);

    const roughnessMap = createBrushedMetalMap(256);
    const heroRig = new THREE.Group();
    const { plateGroup, disposables: plateDisposables } = buildPlateAssembly(roughnessMap);
    const { orbitGroup, rings, updateNodes, disposables: orbitDisposables } = buildOrbitalSystem();
    const { ticks, disposables: tickDisposables } = buildPrecisionTicks();

    plateGroup.rotation.set(0.24, -0.36, 0.12);
    heroRig.add(plateGroup);
    heroRig.add(orbitGroup);
    scene.add(heroRig);
    scene.add(ticks);

    // Expose inspection hook required by /site-check without interfering with app logic
    window.__app = { renderer, scene, camera, heroRig };

    const reducedMotionQuery = window.matchMedia('(prefers-reduced-motion: reduce)');
    let isReducedMotion = reducedMotionQuery.matches;
    const isTouchOnly = window.matchMedia('(hover: none)').matches;

    let baseRigX = 0;
    let baseRigY = 0;
    let baseRigZ = 0;
    let baseCamZ = isCenteredStage ? 5.4 : 6.2;

    const layoutScene = () => {
        const width = Math.max(heroSection.clientWidth, 1);
        const height = Math.max(heroSection.clientHeight, 1);
        const aspect = width / height;
        const maxDpr = width < 768 ? 1.5 : 2;

        renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, maxDpr));
        renderer.setSize(width, height, false);

        // Widen vertical FOV on narrow frames so the orbital rings stay cleanly framed
        camera.fov = aspect < 1 ? Math.min(54, 38 / Math.max(aspect, 0.65)) : 38;
        camera.aspect = aspect;
        camera.updateProjectionMatrix();

        if (isCenteredStage) {
            baseRigX = 0;
            baseRigY = 0;
            baseRigZ = 0;
            baseCamZ = width < 540 ? 6.0 : 5.35;
            heroRig.scale.setScalar(width < 540 ? 0.92 : 1.06);
        } else if (width >= 992) {
            baseRigX = 1.62;
            baseRigY = -0.04;
            baseRigZ = 0;
            baseCamZ = 6.2;
            heroRig.scale.setScalar(1.0);
        } else {
            baseRigX = 0;
            baseRigY = -1.15;
            baseRigZ = -0.65;
            baseCamZ = 6.2;
            heroRig.scale.setScalar(0.84);
        }
    };

    const pointer = {
        targetX: 0,
        targetY: 0,
        currentX: 0,
        currentY: 0,
        lastMoveMs: performance.now(),
    };

    const scrollState = {
        target: 0,
        current: 0,
    };

    const updateScrollTarget = () => {
        const rect = heroSection.getBoundingClientRect();
        const span = Math.max(rect.height, 1);
        scrollState.target = THREE.MathUtils.clamp(-rect.top / span, 0, 1);
    };

    const onPointerMove = (event) => {
        if (isReducedMotion) return;
        const rect = heroSection.getBoundingClientRect();
        if (rect.width <= 0 || rect.height <= 0) return;
        const nx = ((event.clientX - rect.left) / rect.width) * 2 - 1;
        const ny = ((event.clientY - rect.top) / rect.height) * 2 - 1;
        pointer.targetX = Math.tanh(nx * 1.15);
        pointer.targetY = Math.tanh(ny * 1.15);
        pointer.lastMoveMs = performance.now();
    };

    window.addEventListener('pointermove', onPointerMove, { passive: true });
    window.addEventListener('scroll', updateScrollTarget, { passive: true });

    layoutScene();
    updateScrollTarget();
    scrollState.current = scrollState.target;

    let heroVisible = true;
    let disposed = false;
    let rafId = null;
    let lastTime = performance.now();
    let elapsed = 0;

    const renderFrame = (now) => {
        const dt = Math.min(0.05, Math.max(0.001, (now - lastTime) / 1000));
        lastTime = now;

        if (!isReducedMotion) {
            elapsed += dt;
            const isIdle = isTouchOnly || now - pointer.lastMoveMs > 3500;
            const desiredX = isIdle ? Math.sin(elapsed * 0.48) * 0.28 : pointer.targetX;
            const desiredY = isIdle ? Math.cos(elapsed * 0.36) * 0.16 : pointer.targetY;

            const cursorAlpha = 1 - Math.exp(-6.5 * dt);
            pointer.currentX += (desiredX - pointer.currentX) * cursorAlpha;
            pointer.currentY += (desiredY - pointer.currentY) * cursorAlpha;

            const scrollAlpha = 1 - Math.exp(-8.0 * dt);
            scrollState.current += (scrollState.target - scrollState.current) * scrollAlpha;
        }

        const sp = scrollState.current;
        const px = pointer.currentX;
        const py = pointer.currentY;

        heroRig.position.set(
            baseRigX + px * 0.24,
            baseRigY - py * 0.16 + sp * 0.38,
            baseRigZ - sp * 0.55,
        );

        heroRig.rotation.y = -0.22 + px * 0.36 + sp * 0.55;
        heroRig.rotation.x = 0.12 - py * 0.24 + sp * 0.22;

        plateGroup.rotation.z = 0.12 + elapsed * 0.14 + sp * 0.72;

        rings.forEach(({ mesh, spec }, idx) => {
            const dir = idx % 2 === 0 ? 1 : -1;
            mesh.rotation.x = spec.tiltX + sp * (0.28 * dir) - py * 0.1;
            mesh.rotation.y = spec.tiltY + sp * 0.24 + px * 0.12;
            mesh.rotation.z = elapsed * (0.08 * dir);
        });

        updateNodes(elapsed);

        ticks.position.x = -px * 0.18;
        ticks.position.y = py * 0.12 + sp * 0.45;

        camera.position.x = px * 0.18;
        camera.position.y = 0.05 - py * 0.12;
        camera.position.z = baseCamZ - sp * 0.45;
        camera.lookAt(baseRigX * 0.42, baseRigY * 0.5, 0);

        renderer.render(scene, camera);
    };

    const tick = (now) => {
        rafId = null;
        if (disposed || !heroVisible || document.hidden || isReducedMotion) return;
        renderFrame(now);
        rafId = window.requestAnimationFrame(tick);
    };

    const ensureLoop = () => {
        if (disposed) return;
        if (isReducedMotion) {
            renderFrame(performance.now());
            return;
        }
        if (heroVisible && !document.hidden && rafId === null) {
            lastTime = performance.now();
            rafId = window.requestAnimationFrame(tick);
        }
    };

    // Initial synchronous draw so first paint is never blank
    renderFrame(performance.now());
    window.__ready = true;

    const resizeObserver = new ResizeObserver(() => {
        layoutScene();
        renderFrame(performance.now());
    });
    resizeObserver.observe(heroSection);

    const intersectionObserver = new IntersectionObserver(
        (entries) => {
            heroVisible = entries[0]?.isIntersecting ?? true;
            if (heroVisible) ensureLoop();
        },
        { threshold: 0.01 },
    );
    intersectionObserver.observe(heroSection);

    const onVisibilityChange = () => {
        if (!document.hidden) ensureLoop();
    };
    document.addEventListener('visibilitychange', onVisibilityChange);

    const onReducedMotionChange = (event) => {
        isReducedMotion = event.matches;
        if (isReducedMotion && rafId !== null) {
            window.cancelAnimationFrame(rafId);
            rafId = null;
        }
        ensureLoop();
    };
    reducedMotionQuery.addEventListener('change', onReducedMotionChange);

    const cleanup = () => {
        if (disposed) return;
        disposed = true;
        if (rafId !== null) window.cancelAnimationFrame(rafId);
        resizeObserver.disconnect();
        intersectionObserver.disconnect();
        window.removeEventListener('pointermove', onPointerMove);
        window.removeEventListener('scroll', updateScrollTarget);
        document.removeEventListener('visibilitychange', onVisibilityChange);
        reducedMotionQuery.removeEventListener('change', onReducedMotionChange);

        for (const group of [plateDisposables, orbitDisposables, tickDisposables]) {
            group.geometries.forEach((g) => g.dispose());
            group.materials.forEach((m) => m.dispose());
        }
        roughnessMap.dispose();
        envTarget.dispose();
        renderer.dispose();
    };

    canvas.addEventListener('webglcontextlost', (event) => {
        event.preventDefault();
        if (rafId !== null) {
            window.cancelAnimationFrame(rafId);
            rafId = null;
        }
    });
    window.addEventListener('pagehide', cleanup, { once: true });

    ensureLoop();
}

if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', mountHeroScene, { once: true });
} else {
    mountHeroScene();
}
