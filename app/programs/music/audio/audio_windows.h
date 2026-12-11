#include <windows.h>
#include <stdint.h>

/* Own the process and pipe handles here so each short-lived ffplay child is
 * reaped with its streams, and a CreateProcess failure is recoverable. */
static DWORD vtk_music_process_start(LPCWSTR executable, LPWSTR line,
                                     HANDLE *process, HANDLE *output) {
    SECURITY_ATTRIBUTES security = {sizeof(security), NULL, TRUE};
    PROCESS_INFORMATION info = {0};
    STARTUPINFOEXW startup = {0};
    HANDLE input = INVALID_HANDLE_VALUE, read = NULL, write = NULL;
    SIZE_T size = 0;
    BOOL initialized = FALSE;
    DWORD code;

    input = CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                        &security, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (input == INVALID_HANDLE_VALUE || !CreatePipe(&read, &write, &security, 0)
        || !SetHandleInformation(read, HANDLE_FLAG_INHERIT, 0))
        goto failed;

    InitializeProcThreadAttributeList(NULL, 1, 0, &size);
    startup.lpAttributeList = HeapAlloc(GetProcessHeap(), 0, size);
    if (!startup.lpAttributeList) {
        SetLastError(ERROR_NOT_ENOUGH_MEMORY);
        goto failed;
    }
    initialized = InitializeProcThreadAttributeList(startup.lpAttributeList, 1, 0, &size);
    if (!initialized)
        goto failed;
    HANDLE inherited[] = {input, write};
    if (!UpdateProcThreadAttribute(startup.lpAttributeList, 0,
            PROC_THREAD_ATTRIBUTE_HANDLE_LIST, inherited, sizeof(inherited), NULL, NULL))
        goto failed;

    startup.StartupInfo.cb = sizeof(startup);
    startup.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    startup.StartupInfo.hStdInput = input;
    startup.StartupInfo.hStdOutput = write;
    startup.StartupInfo.hStdError = write;
    if (!CreateProcessW(executable, line, NULL, NULL, TRUE,
            EXTENDED_STARTUPINFO_PRESENT | CREATE_NO_WINDOW, NULL, NULL,
            &startup.StartupInfo, &info))
        goto failed;
    *process = info.hProcess;
    *output = read;
    CloseHandle(info.hThread);
    code = 0;
    goto cleanup;

failed:
    code = GetLastError();
    if (read) CloseHandle(read);
cleanup:
    if (initialized) DeleteProcThreadAttributeList(startup.lpAttributeList);
    if (startup.lpAttributeList) HeapFree(GetProcessHeap(), 0, startup.lpAttributeList);
    if (input != INVALID_HANDLE_VALUE) CloseHandle(input);
    if (write) CloseHandle(write);
    return code;
}

static DWORD vtk_music_process_read(HANDLE output, unsigned char *buf, DWORD capacity) {
    DWORD available = 0, count = 0;
    if (PeekNamedPipe(output, NULL, 0, NULL, &available, NULL) && available)
        ReadFile(output, buf, available < capacity ? available : capacity, &count, NULL);
    return count;
}

static BOOL vtk_music_process_result(HANDLE process, uint32_t *code) {
    DWORD status;
    if (WaitForSingleObject(process, 0) != WAIT_OBJECT_0 || !GetExitCodeProcess(process, &status))
        return FALSE;
    *code = status;
    return TRUE;
}

static void vtk_music_process_close(HANDLE process, HANDLE output) {
    if (WaitForSingleObject(process, 0) == WAIT_TIMEOUT && TerminateProcess(process, 1))
        WaitForSingleObject(process, INFINITE);
    CloseHandle(process);
    CloseHandle(output);
}
