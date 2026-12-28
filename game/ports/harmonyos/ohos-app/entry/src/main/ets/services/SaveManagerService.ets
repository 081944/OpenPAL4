// 游戏存档导入 / 导出服务（参考 sdl_ohos 的 SaveService + DocManagerService）：
// 存档位于应用沙箱 filesDir/saves/save，采用纯数字槽位，<slot>.dat 与 <slot>.png 成套出现。
// 导出：把选中槽位的成套文件打包成单个 ZIP，一次选择即可完成；
// 导入：支持 ZIP 存档包或散装 .dat/.png，强制成套校验，重名可自动改名到空闲槽位 / 覆盖 / 跳过。
// 文档 URI 不支持 copyFileSync，统一使用 openSync + 1MB 分块 readSync/writeSync。
import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { zlib } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'PAL4/Saves';
const CHUNK: number = 1024 * 1024;
const MAX_SLOT: number = 99;
const SLOT_NAME_RE: RegExp = /^([0-9]{1,2})\.(dat|png)$/i;

export interface SaveEntry {
  name: string;
  size: number;
  path: string;
}

export interface SaveSlot {
  slot: string;
  dat: SaveEntry | null;
  png: SaveEntry | null;
}

export type ConflictPolicy = 'rename' | 'overwrite' | 'skip';

export interface ImportReport {
  done: number;
  skipped: number;
  renamed: number;
  warnings: string[];
}

interface PendingPair {
  dat: Uint8Array | null;
  png: Uint8Array | null;
}

interface PendingWrite {
  to: string;
  ext: string;
  data: Uint8Array;
}

interface SlotPlan {
  source: string;
  target: string;
  writes: PendingWrite[];
  renamed: boolean;
}

interface GroupedSlot {
  slot: string;
  pair: PendingPair;
}

interface CommitEntry {
  dest: string;
  backup: string | null;
}

export class SaveManagerService {
  private saveDir: string;

  constructor(filesDir: string) {
    this.saveDir = filesDir + '/saves/save';
  }

  getSaveDir(): string {
    return this.saveDir;
  }

  private ensureDir(dir: string): void {
    try {
      if (!fs.accessSync(dir)) fs.mkdirSync(dir, true);
    } catch (e) { /* 目录已存在 */ }
  }

  private removeDir(dir: string): void {
    try {
      if (!fs.accessSync(dir)) return;
      const names: string[] = fs.listFileSync(dir);
      for (const name of names) {
        const p = dir + '/' + name;
        try {
          if (fs.statSync(p).isDirectory()) this.removeDir(p);
          else fs.unlinkSync(p);
        } catch (e) { /* 忽略单个条目 */ }
      }
      fs.rmdirSync(dir);
    } catch (e) { /* 忽略清理失败 */ }
  }

  /** 按槽位分组列出 .dat / .png，供面板成套勾选 */
  listSlots(): SaveSlot[] {
    this.ensureDir(this.saveDir);
    const map = new Map<string, SaveSlot>();
    try {
      const names: string[] = fs.listFileSync(this.saveDir);
      for (const name of names) {
        if (name.startsWith('.')) continue;
        const m = SLOT_NAME_RE.exec(name);
        if (m === null) continue;
        const slotNum = Number(m[1]);
        if (slotNum < 0 || slotNum > MAX_SLOT) continue;
        const slot = String(slotNum);
        const path = this.saveDir + '/' + name;
        let size = 0;
        try {
          size = fs.statSync(path).size;
        } catch (e) { continue; }
        let item = map.get(slot);
        if (item === undefined) {
          item = { slot: slot, dat: null, png: null };
          map.set(slot, item);
        }
        const entry: SaveEntry = { name: name, size: size, path: path };
        if (m[2].toLowerCase() === 'dat') item.dat = entry;
        else item.png = entry;
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'listSlots failed: %{public}s', `${e}`);
    }
    const keys: string[] = Array.from(map.keys()).sort((a: string, b: string): number => Number(a) - Number(b));
    const result: SaveSlot[] = [];
    for (const key of keys) {
      const value = map.get(key);
      if (value !== undefined) result.push(value);
    }
    return result;
  }

  /**
   * 导入存档：接受 ZIP 存档包或散装 .dat/.png。
   * 1) 先全部读入内存并做成套校验，防止只导入一半导致游戏读档出错；
   * 2) 按 policy 处理重名（默认自动改名到空闲数字槽位）；
   * 3) 规划完成后统一写入，避免半套落盘。
   */
  async importSaves(ctx: common.UIAbilityContext, policy: ConflictPolicy,
                    onStatus: (msg: string) => void): Promise<ImportReport> {
    const report: ImportReport = { done: 0, skipped: 0, renamed: 0, warnings: [] };
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 100;
    options.selectMode = picker.DocumentSelectMode.FILE;
    const docPicker = new picker.DocumentViewPicker(ctx);
    const uris: string[] = await docPicker.select(options);
    if (!uris || uris.length === 0) {
      onStatus('未选择文件');
      return report;
    }
    this.ensureDir(this.saveDir);
    const tmpRoot = ctx.filesDir + '/.pal4_import_' + Date.now();
    this.ensureDir(tmpRoot);
    const files = new Map<string, Uint8Array>();
    try {
      for (let i = 0; i < uris.length; i++) {
        const rawName = SaveManagerService.fileNameFrom(uris[i]);
        const lower = rawName.toLowerCase();
        if (lower.endsWith('.zip')) {
          onStatus('解压存档包 ' + rawName + ' ...');
          const zipPath = tmpRoot + '/pack_' + i + '.zip';
          const outDir = tmpRoot + '/out_' + i;
          if (!await this.copyToPath(uris[i], zipPath)) {
            report.warnings.push('读取存档包失败：' + rawName);
            continue;
          }
          try {
            this.ensureDir(outDir);
            await zlib.decompressFile(zipPath, outDir, {});
            this.collectFiles(outDir, files, 0);
          } catch (e) {
            report.warnings.push('解压失败：' + rawName + ' ' + `${e}`);
          }
        } else if (SLOT_NAME_RE.test(rawName)) {
          const bytes = await this.readUriBytes(uris[i]);
          if (bytes !== null) files.set(SaveManagerService.canonicalName(rawName), bytes);
          else report.warnings.push('读取失败：' + rawName);
        } else {
          report.warnings.push('忽略非存档文件：' + rawName);
        }
      }

      // 按槽位归类
      const grouped = new Map<string, PendingPair>();
      const fileEntries = Array.from(files.entries());
      for (let i = 0; i < fileEntries.length; i++) {
        const m = SLOT_NAME_RE.exec(fileEntries[i][0]);
        if (m === null) continue;
        const slot = String(Number(m[1]));
        let pair = grouped.get(slot);
        if (pair === undefined) {
          pair = { dat: null, png: null };
          grouped.set(slot, pair);
        }
        if (m[2].toLowerCase() === 'dat') pair.dat = fileEntries[i][1];
        else pair.png = fileEntries[i][1];
      }

      // 成套校验 + 槽位预留：
      // 先收集本批无需改名的目标槽位并预留，再为冲突项分配空闲槽位并立即占用，
      // 保证同一批导入的多份存档落到互不重叠的槽位（PR #4 审查问题 03）。
      const reserved = new Set<string>();
      const direct: GroupedSlot[] = [];
      const conflicting: GroupedSlot[] = [];
      const slots = Array.from(grouped.keys()).sort((a: string, b: string): number => Number(a) - Number(b));
      for (const slot of slots) {
        const pair = grouped.get(slot);
        if (pair === undefined) continue;
        const existingDat = fs.accessSync(this.saveDir + '/' + slot + '.dat');
        const existingPng = fs.accessSync(this.saveDir + '/' + slot + '.png');
        // 缺的那一半必须在目标目录已存在，否则拒绝导入，避免半套存档
        if (pair.dat === null && !existingDat) {
          report.skipped++;
          report.warnings.push(`槽位 ${slot} 缺少 ${slot}.dat（.dat 与 .png 需成套），已跳过`);
          continue;
        }
        if (pair.png === null && !existingPng) {
          report.skipped++;
          report.warnings.push(`槽位 ${slot} 缺少 ${slot}.png（.dat 与 .png 需成套），已跳过`);
          continue;
        }
        const conflict = (pair.dat !== null && existingDat) || (pair.png !== null && existingPng);
        const groupedEntry: GroupedSlot = { slot: slot, pair: pair };
        if (conflict) conflicting.push(groupedEntry);
        else {
          reserved.add(slot);
          direct.push(groupedEntry);
        }
      }

      const plans: SlotPlan[] = [];
      for (const item of direct) {
        plans.push(this.buildSlotPlan(item.slot, item.slot, item.pair, false));
      }
      for (const item of conflicting) {
        const slot = item.slot;
        if (policy === 'skip') {
          report.skipped++;
          report.warnings.push(`槽位 ${slot} 已存在，按「跳过」策略未导入`);
          continue;
        }
        let target = slot;
        let renamed = false;
        if (policy === 'overwrite') {
          report.warnings.push(`槽位 ${slot} 已存在，按「覆盖」策略替换`);
        } else {
          const free = this.findFreeSlot(reserved);
          if (free < 0) {
            report.skipped++;
            report.warnings.push(`槽位 ${slot} 已存在且无空闲槽位，已跳过`);
            continue;
          }
          target = String(free);
          renamed = true;
          reserved.add(target);
          report.warnings.push(`槽位 ${slot} 已存在 → 自动改名为槽位 ${target}`);
        }
        plans.push(this.buildSlotPlan(slot, target, item.pair, renamed));
      }

      // 按槽位成套暂存、提交与回滚：先写齐整套临时文件，再备份旧档后归位；
      // 任何一步失败都回滚本槽位已提交的文件，绝不先删旧档丢失已有存档。
      const stageDir = tmpRoot + '/stage';
      const backupDir = tmpRoot + '/backup';
      this.ensureDir(stageDir);
      this.ensureDir(backupDir);
      for (const plan of plans) {
        const staged: string[] = [];
        let ready = plan.writes.length > 0;
        for (let i = 0; i < plan.writes.length; i++) {
          const tmp = stageDir + '/' + plan.target + '.' + plan.writes[i].ext + '.tmp' + i;
          if (!this.writeBytes(tmp, plan.writes[i].data)) {
            report.warnings.push('暂存失败：' + plan.target + '.' + plan.writes[i].ext);
            ready = false;
            break;
          }
          staged.push(tmp);
        }
        if (!ready) {
          for (const tmp of staged) {
            try { fs.unlinkSync(tmp); } catch (e) { /* 忽略 */ }
          }
          continue;
        }
        const committed: CommitEntry[] = [];
        let slotFailed = false;
        for (let i = 0; i < plan.writes.length; i++) {
          const ext = plan.writes[i].ext;
          const dest = this.saveDir + '/' + plan.target + '.' + ext;
          const backup = backupDir + '/' + plan.target + '.' + ext;
          let backedUp = false;
          if (fs.accessSync(dest)) {
            const old = this.readPathBytes(dest);
            backedUp = old !== null && this.writeBytes(backup, old);
            if (!backedUp) {
              report.warnings.push('备份失败，已跳过槽位：' + plan.target);
              slotFailed = true;
              break;
            }
            try { fs.unlinkSync(dest); } catch (e) {
              report.warnings.push('清理旧档失败：' + dest);
              slotFailed = true;
              break;
            }
          }
          try {
            fs.renameSync(staged[i], dest);
          } catch (e) {
            try { fs.unlinkSync(staged[i]); } catch (e2) { /* 忽略 */ }
            report.warnings.push('归位失败：' + plan.target + '.' + ext);
            slotFailed = true;
            break;
          }
          const entry: CommitEntry = { dest: dest, backup: backedUp ? backup : null };
          committed.push(entry);
        }
        if (slotFailed) {
          for (let j = committed.length - 1; j >= 0; j--) {
            const entry = committed[j];
            try { fs.unlinkSync(entry.dest); } catch (e) { /* 忽略 */ }
            if (entry.backup !== null) {
              try { fs.renameSync(entry.backup, entry.dest); } catch (e) { /* 忽略 */ }
            }
          }
          for (let i = committed.length; i < staged.length; i++) {
            try { fs.unlinkSync(staged[i]); } catch (e) { /* 忽略 */ }
          }
          continue;
        }
        report.done++;
        if (plan.renamed) report.renamed++;
        hilog.info(DOMAIN, TAG, 'imported slot %{public}s -> %{public}s', plan.source, plan.target);
      }
      const summary = report.done > 0
        ? `导入完成：${report.done} 个槽位${report.renamed > 0 ? `，自动改名 ${report.renamed} 个` : ''}，重启游戏后生效`
        : '导入未完成：没有可用的成套存档';
      onStatus(summary);
      return report;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'importSaves failed: %{public}s', `${e}`);
      report.warnings.push('导入异常：' + `${e}`);
      onStatus('导入异常：' + `${e}`);
      return report;
    } finally {
      this.removeDir(tmpRoot);
    }
  }

  /** 把选中槽位的 .dat/.png 打包成单个 ZIP，一次选择即可导出整套 */
  async exportSaves(ctx: common.UIAbilityContext, slots: string[],
                    onStatus: (msg: string) => void): Promise<number> {
    const paths: string[] = [];
    for (const slot of slots) {
      const dat = this.saveDir + '/' + slot + '.dat';
      const png = this.saveDir + '/' + slot + '.png';
      if (fs.accessSync(dat)) paths.push(dat);
      if (fs.accessSync(png)) paths.push(png);
    }
    if (paths.length === 0) {
      onStatus('没有可导出的存档');
      return 0;
    }
    const tmpDir = ctx.filesDir + '/.pal4_export_' + Date.now();
    this.ensureDir(tmpDir);
    try {
      const exportFiles: string[] = [];
      for (const p of paths) {
        const name = SaveManagerService.fileNameFrom(p);
        const dst = tmpDir + '/' + name;
        const bytes = this.readPathBytes(p);
        if (bytes !== null && this.writeBytes(dst, bytes)) exportFiles.push(dst);
      }
      if (exportFiles.length === 0) {
        onStatus('导出准备失败');
        return 0;
      }
      const zipName = 'PAL4_saves_' + SaveManagerService.stamp() + '.zip';
      const zipPath = tmpDir + '/' + zipName;
      onStatus('正在打包 ' + exportFiles.length + ' 个存档文件 ...');
      await zlib.compressFiles(exportFiles, zipPath, {
        level: zlib.CompressLevel.COMPRESS_LEVEL_BEST_SPEED
      });
      const saveOptions = new picker.DocumentSaveOptions();
      saveOptions.newFileNames = [zipName];
      const docPicker = new picker.DocumentViewPicker(ctx);
      const destUris: string[] = await docPicker.save(saveOptions);
      if (!destUris || destUris.length === 0) {
        onStatus('未选择导出位置');
        return 0;
      }
      onStatus('导出 ' + zipName + ' ...');
      const ok = await this.copyToUri(zipPath, destUris[0]);
      onStatus(ok
        ? `导出完成：${zipName}（含 ${exportFiles.length} 个文件）`
        : '导出失败：' + zipName);
      return ok ? exportFiles.length : 0;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'exportSaves failed: %{public}s', `${e}`);
      onStatus('导出异常：' + `${e}`);
      return 0;
    } finally {
      this.removeDir(tmpDir);
    }
  }

  private findFreeSlot(reserved?: Set<string>): number {
    for (let i = 0; i <= MAX_SLOT; i++) {
      const slot = String(i);
      if (reserved !== undefined && reserved.has(slot)) continue;
      if (!fs.accessSync(this.saveDir + '/' + i + '.dat') &&
          !fs.accessSync(this.saveDir + '/' + i + '.png')) return i;
    }
    return -1;
  }

  private buildSlotPlan(slot: string, target: string, pair: PendingPair, renamed: boolean): SlotPlan {
    const writes: PendingWrite[] = [];
    if (pair.dat !== null) writes.push({ to: target, ext: 'dat', data: pair.dat });
    if (pair.png !== null) writes.push({ to: target, ext: 'png', data: pair.png });
    // 自动改名时若只提供了半套，把原槽位已有的另一半一并带到新槽位，保证成套
    if (target !== slot) {
      if (pair.dat !== null && pair.png === null && fs.accessSync(this.saveDir + '/' + slot + '.png')) {
        const png = this.readPathBytes(this.saveDir + '/' + slot + '.png');
        if (png !== null) writes.push({ to: target, ext: 'png', data: png });
      }
      if (pair.png !== null && pair.dat === null && fs.accessSync(this.saveDir + '/' + slot + '.dat')) {
        const dat = this.readPathBytes(this.saveDir + '/' + slot + '.dat');
        if (dat !== null) writes.push({ to: target, ext: 'dat', data: dat });
      }
    }
    return { source: slot, target: target, writes: writes, renamed: renamed };
  }

  private collectFiles(dir: string, files: Map<string, Uint8Array>, depth: number): void {
    if (depth > 3) return;
    let names: string[] = [];
    try {
      names = fs.listFileSync(dir);
    } catch (e) { return; }
    for (const name of names) {
      const p = dir + '/' + name;
      try {
        const st = fs.statSync(p);
        if (st.isDirectory()) {
          this.collectFiles(p, files, depth + 1);
        } else if (SLOT_NAME_RE.test(name)) {
          const bytes = this.readPathBytes(p);
          if (bytes !== null) files.set(SaveManagerService.canonicalName(name), bytes);
        }
      } catch (e) { /* 忽略单个条目 */ }
    }
  }

  private async readUriBytes(uri: string): Promise<Uint8Array | null> {
    let fd = -1;
    try {
      const size = fs.statSync(uri).size;
      const f = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      fd = f.fd;
      return this.readFdBytes(fd, size);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'readUriBytes failed: %{public}s', `${e}`);
      return null;
    } finally {
      if (fd >= 0) { try { fs.closeSync(fd); } catch (e) { /* 忽略 */ } }
    }
  }

  private readPathBytes(path: string): Uint8Array | null {
    let fd = -1;
    try {
      const size = fs.statSync(path).size;
      const f = fs.openSync(path, fs.OpenMode.READ_ONLY);
      fd = f.fd;
      return this.readFdBytes(fd, size);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'readPathBytes failed: %{public}s', `${e}`);
      return null;
    } finally {
      if (fd >= 0) { try { fs.closeSync(fd); } catch (e) { /* 忽略 */ } }
    }
  }

  private readFdBytes(fd: number, size: number): Uint8Array {
    const out = new Uint8Array(size);
    if (size <= 0) return out;
    const buf = new ArrayBuffer(CHUNK);
    let offset = 0;
    while (offset < size) {
      const len = Math.min(CHUNK, size - offset);
      // fileIo.readSync 的 options.offset 是文件内偏移，必须随已读字节推进，否则会反复读文件头
      const read = fs.readSync(fd, buf, { offset: offset, length: len });
      if (read <= 0) break;
      out.set(new Uint8Array(buf, 0, read), offset);
      offset += read;
    }
    return offset === size ? out : out.subarray(0, offset);
  }

  private writeBytes(dest: string, bytes: Uint8Array): boolean {
    let fd = -1;
    try {
      const f = fs.openSync(dest, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
      fd = f.fd;
      const view = bytes.slice();
      let offset = 0;
      while (offset < view.length) {
        const len = Math.min(CHUNK, view.length - offset);
        const written = fs.writeSync(fd, view.buffer, { offset: offset, length: len });
        if (written <= 0) break;
        offset += written;
      }
      return offset === view.length;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'writeBytes failed: %{public}s', `${e}`);
      return false;
    } finally {
      if (fd >= 0) { try { fs.closeSync(fd); } catch (e) { /* 忽略 */ } }
    }
  }

  private async copyToPath(sourceUri: string, dest: string): Promise<boolean> {
    let srcFd = -1;
    let dstFd = -1;
    try {
      const src = fs.openSync(sourceUri, fs.OpenMode.READ_ONLY);
      srcFd = src.fd;
      const dst = fs.openSync(dest,
        fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
      dstFd = dst.fd;
      const buf = new ArrayBuffer(CHUNK);
      const total = fs.statSync(sourceUri).size;
      let copied = 0;
      while (copied < total) {
        const read = fs.readSync(srcFd, buf, { offset: copied, length: CHUNK });
        if (read <= 0) break;
        fs.writeSync(dstFd, buf, { offset: copied, length: read });
        copied += read;
      }
      return copied === total;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'copyToPath failed: %{public}s', `${e}`);
      return false;
    } finally {
      if (srcFd >= 0) { try { fs.closeSync(srcFd); } catch (e) { /* 忽略 */ } }
      if (dstFd >= 0) { try { fs.closeSync(dstFd); } catch (e) { /* 忽略 */ } }
    }
  }

  private async copyToUri(sourcePath: string, destUri: string): Promise<boolean> {
    let srcFd = -1;
    let dstFd = -1;
    try {
      const src = fs.openSync(sourcePath, fs.OpenMode.READ_ONLY);
      srcFd = src.fd;
      const dst = fs.openSync(destUri, fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      dstFd = dst.fd;
      const buf = new ArrayBuffer(CHUNK);
      const total = fs.statSync(sourcePath).size;
      let copied = 0;
      while (copied < total) {
        const read = fs.readSync(srcFd, buf, { offset: copied, length: CHUNK });
        if (read <= 0) break;
        fs.writeSync(dstFd, buf, { offset: copied, length: read });
        copied += read;
      }
      return copied === total;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'copyToUri failed: %{public}s', `${e}`);
      return false;
    } finally {
      if (srcFd >= 0) { try { fs.closeSync(srcFd); } catch (e) { /* 忽略 */ } }
      if (dstFd >= 0) { try { fs.closeSync(dstFd); } catch (e) { /* 忽略 */ } }
    }
  }

  private static canonicalName(name: string): string {
    const m = SLOT_NAME_RE.exec(name);
    return m === null ? '' : String(Number(m[1])) + '.' + m[2].toLowerCase();
  }

  private static fileNameFrom(uri: string): string {
    const clean = uri.split('?')[0];
    const idx = clean.lastIndexOf('/');
    return idx >= 0 ? decodeURIComponent(clean.slice(idx + 1)) : '';
  }

  private static stamp(): string {
    const d = new Date();
    const pad = (n: number): string => n < 10 ? '0' + n : String(n);
    return `${d.getFullYear()}${pad(d.getMonth() + 1)}${pad(d.getDate())}_` +
      `${pad(d.getHours())}${pad(d.getMinutes())}${pad(d.getSeconds())}`;
  }
}
