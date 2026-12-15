import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatProgressSpinnerModule } from '@angular/material/progress-spinner';
import { Router } from '@angular/router';
import { environment } from '../../../environments/environment';
import { isProdConfigPlaceholder } from '../../../environments/environment.model';
import { AuthService } from '../../core/auth/auth.service';

@Component({
  selector: 'tashil-login-page',
  imports: [
    ReactiveFormsModule,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatInputModule,
    MatProgressSpinnerModule,
  ],
  templateUrl: './login-page.html',
  styleUrl: './login-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class LoginPageComponent {
  private readonly fb = inject(FormBuilder);
  private readonly authService = inject(AuthService);
  private readonly router = inject(Router);

  protected readonly useEmulators = environment.useEmulators;
  protected readonly configPlaceholderWarning = isProdConfigPlaceholder(environment);
  protected readonly projectId = environment.firebase.projectId ?? 'tashil-erp';
  protected readonly submitting = signal(false);
  protected readonly hidePassword = signal(true);
  protected readonly errorMessage = this.authService.errorMessage;

  protected readonly form = this.fb.nonNullable.group({
    email: ['', [Validators.required, Validators.email]],
    password: ['', [Validators.required, Validators.minLength(6)]],
  });

  protected togglePasswordVisibility(): void {
    this.hidePassword.update((current) => !current);
  }

  protected async submit(): Promise<void> {
    if (this.submitting()) {
      return;
    }
    this.form.markAllAsTouched();
    if (this.form.invalid) {
      return;
    }

    const { email, password } = this.form.getRawValue();
    this.submitting.set(true);
    this.authService.clearError();

    try {
      await this.authService.signIn(email, password);
      await this.router.navigateByUrl('/overview');
    } catch {
      // Error state is managed cleanly via AuthService.errorMessage.
    } finally {
      this.submitting.set(false);
    }
  }
}
